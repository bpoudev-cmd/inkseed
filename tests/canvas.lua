require("setupkoenv")
local home=assert(arg[1])
package.path=home.."/inkseed.koplugin/?.lua;"..package.path
G_defaults=require("luadefaults"):open()
G_reader_settings=require("luasettings"):open(home.."/settings.reader.lua")
local BB=require("ffi/blitbuffer")
BB:setUseCBB(true)
BB:enableCBB(true)
local Device=require("device")
require("document/canvascontext"):init(Device)
require("ui/bidi").setup()
local UI=require("ui/uimanager")
local Canvas=require("inkseed_canvas")
local page=assert(require("inkseed_page").encode("Fast ink"))
local c=Canvas:new{page=page}
UI:show(c,"full")
UI:forceRePaint()
local time=require("ui/time")
local C=require("ffi").C
local input=Device.input
input.wacom_protocol=true
assert(c.stylus and input.stylus_callback==c.stylus)
local now=time.now()
time.now=function() return now end
local function tick(ms)
    now=now+time.ms(ms)
    UI:_checkTasks()
    UI:forceRePaint()
end
local function key(code,value)
    input:handleKeyBoardEv{type=C.EV_KEY,code=code,value=value}
end
-- Exercise KOReader's Wacom slot tracking and stylus routing, after the
-- device-specific conversion from digitizer units to display pixels.
local function sample(x,y)
    if x then
        input:handleTouchEv{type=C.EV_ABS,code=C.ABS_X,value=x}
        input:handleTouchEv{type=C.EV_ABS,code=C.ABS_Y,value=y}
    end
    local events=input:handleTouchEv{type=C.EV_SYN,code=C.SYN_REPORT,time={sec=1,usec=0}}
    assert(#events==0,"pen leaked into gestures")
end
local function lift()
    key(C.BTN_TOUCH,0)
    sample()
    tick(0)
    assert(not c.active and not c.pending and not c.pen_slot)
end
local function pixel(buf,x,y)
    return buf:getPixel(x,y):getColor8().a
end
local x,y=c.x0+c.step*10,c.y0+c.step*10
local original=BB.tostring(c.buf)
-- Count bytes copied from BB8 independently of requested refresh rectangles.
local copied=0
local paint=c.paintTo
function c:paintTo(bb,dx,dy)
    paint(self,{blitFrom=function(_,src,tx,ty,sx,sy,w,h)
        copied=copied+w*h
        bb:blitFrom(src,tx,ty,sx,sy,w,h)
    end},dx,dy)
end
assert(pixel(c.buf,x,y)==255)
key(C.BTN_TOOL_PEN,1)
key(C.BTN_TOUCH,1)
sample(x,y)
assert(#page.strokes==1 and #page.strokes[1]==2 and pixel(c.buf,x,y)==0)
tick(0)
assert(pixel(Device.screen.bb,x,y)==0 and c.stats.frames==1)
c:onGesture{ges="touch",pos={x=x+20,y=y}}
c:onGesture{ges="tap",pos={x=x+20,y=y}}
assert(#page.strokes==1 and c.active==page.strokes[1])

-- A burst with no display ticks must enqueue only one frame. Then simulate
-- 250 Hz input for 960 ms, processing the real UI task queue at each step.
for i=1,100 do sample(x+i,y) end
local tasks=0
for _,task in ipairs(UI._task_queue) do if task.action==c.flush then tasks=tasks+1 end end
assert(tasks==1 and c.stats.frames==1)
for i=1,240 do
    sample(x+100+i,y+i)
    tick(4)
end
lift()
local stats=c.stats
assert(stats.samples==341 and #page.strokes[1]==682)
assert(stats.frames>=25 and stats.frames<=32)
assert(copied==stats.pixels and copied<c.dimen.w*c.dimen.h)
c.paintTo=nil
assert(stats.wait<=time.ms(37))
print("Ink trace:",stats.samples,"samples,",stats.frames,"frames,",stats.pixels,"requested pixels")
local screen=BB.tostring(Device.screen.bb)
local drawn=BB.tostring(c.buf)
tick(400)
assert(not c.cleanup_area and not c.stats)
c:redraw()
tick(0)
assert(BB.tostring(c.buf)==drawn and BB.tostring(Device.screen.bb)==screen)
c:move(page.strokes,page.redo)
assert(BB.tostring(c.buf)==original)
c:move(page.redo,page.strokes)
assert(BB.tostring(c.buf)==drawn)

-- Reject finger-only strokes on Wacom. Erase over the finder pattern and
-- across previously drawn ink. Its protected black pixels must survive.
c:onGesture{ges="tap",pos={x=x,y=y}}
assert(not c.stylus(input,{slot=input.pen_slot,id=5,tool=0,x=x,y=y}))
assert(#page.strokes==1)
key(C.BTN_TOOL_RUBBER,1)
key(C.BTN_TOUCH,1)
sample(x,y)
sample(c.x0+2,c.y0+2)
lift()
assert(page.strokes[2].erase and pixel(c.buf,x,y)==255)
assert(pixel(c.buf,c.x0+2,c.y0+2)==0)
assert(pixel(c.buf,c.x0+c.step+2,c.y0+c.step+2)==255)
local erased=BB.tostring(c.buf)
c:redraw()
assert(BB.tostring(c.buf)==erased)

-- A contact starting outside the stencil must go through gesture detection
-- even when dragged onto the canvas. Modal windows also keep their input.
local function captured(id,px,py)
    return input.stylus_callback(input,{slot=input.pen_slot,id=id,x=px,y=py,tool=1})
end
assert(not captured(4,10,10) and not captured(4,x,y) and not captured(-1,x,y))
local dialog=require("ui/widget/infomessage"):new{text="Modal"}
UI:show(dialog)
assert(not captured(4,x,y) and not captured(-1,x,y))
UI:close(dialog)
assert(#page.strokes==2)
local rotate=Device.screen.getTouchRotation
Device.screen.getTouchRotation=function(s) return s.DEVICE_ROTATED_UPSIDE_DOWN end
assert(captured(4,c.dimen.w-x,c.dimen.h-y))
assert(page.strokes[3][1]==10 and page.strokes[3][2]==10)
Device.screen.getTouchRotation=rotate
-- After a blocking refresh, drain more input before scheduling a new paint.
tick(0)
tick(120)
assert(captured(4,x+5,y))
tick(0)
assert(c.pending)
assert(captured(4,x+10,y))
tick(4)
assert(not c.pending and pixel(Device.screen.bb,x+10,y)==0)
c:onSuspend()
assert(not c.active and not c.pen_slot)
c:onResume()
tick(0)
assert(captured(4,x,y))
UI:close(c)
assert(not input.stylus_callback and not c.buf)
tick(500)
assert(not c.pending and not c.cleanup_area)

-- An existing callback must not be stolen. The regular gesture path still
-- works and records just one stroke for touch / pan / release.
local other=function() return false end
input:registerStylusCallback(other)
local fallback=Canvas:new{page=page}
UI:show(fallback)
assert(input.stylus_callback==other)
fallback:onGesture{ges="touch",pos={x=x,y=y}}
fallback:onGesture{ges="pan",pos={x=x+1,y=y+1}}
fallback:onGesture{ges="pan_release",pos={x=x+2,y=y+2}}
assert(#page.strokes==5 and #page.strokes[5]==6)
tick(0)
UI:close(fallback)
assert(input.stylus_callback==other)
input:unregisterStylusCallback()
input.registerStylusCallback=false
local legacy=Canvas:new{page=page}
UI:show(legacy)
legacy:onGesture{ges="touch",pos={x=x,y=y}}
legacy:onGesture{ges="tap",pos={x=x,y=y}}
assert(#page.strokes==6 and #page.strokes[6]==2 and not legacy.active)
tick(0)
UI:close(legacy)
print("Passed canvas")
