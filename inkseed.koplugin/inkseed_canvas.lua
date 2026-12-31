local BB = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local UI = require("ui/uimanager")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextWidget = require("ui/widget/textwidget")
local Font = require("ui/font")
local InputDialog = require("ui/widget/inputdialog")
local Drafts = require("inkseed_drafts")
local ButtonDialog = require("ui/widget/buttondialog")
local InfoMessage = require("ui/widget/infomessage")
local Page = require("inkseed_page")

local Ink = require("inkseed_ink")
local time = require("ui/time")
local logger = require("logger")

local Canvas = InputContainer:extend{
    name="InkseedCanvas", covers_fullscreen=true, disable_double_tap=true,
}
local white,black=BB.COLOR_WHITE,BB.COLOR_BLACK
local min,max,floor=math.min,math.max,math.floor
local function round(x) return floor(x+.5) end
local function clamp(v,a,b) return max(a,min(b,v)) end
local tools={"Fine","Pen","Bold","Eraser"}
local widths={.075,.145,.28,.62}
-- Tool types used by KOReader's device/input.lua.
local PEN,ERASER,HIGHLIGHTER=1,2,3

-- Only one display task can be pending. Incoming samples are already in the
-- backing buffer, so even after a slow E Ink update the next frame is current.
local FRAME = time.ms(33)
function Canvas:queueInk(x,y,right,bottom)
    -- Some E Ink drivers discard updates only one pixel wide or high.
    if right<=x then x=max(0,x-1) end
    if bottom<=y then y=max(0,y-1) end
    local r=self.pending
    if r then
        right,bottom=max(right,r.x+r.w-1),max(bottom,r.y+r.h-1)
        r.x,r.y=min(x,r.x),min(y,r.y)
        r.w,r.h=right-r.x+1,bottom-r.y+1
        return
    end
    self.pending=Geom:new{x=x,y=y,w=right-x+1,h=bottom-y+1}
    self.queued_at=time.now()
    -- If a refresh blocked longer than a frame, give KOReader a chance to
    -- drain the input backlog before asking the panel for another update.
    local wait=self.next_frame and max(time.ms(4),self.next_frame-self.queued_at) or 0
    UI:scheduleIn(time.to_s(wait),self.flush)
end

function Canvas:flushInk()
    local r=self.pending
    if not r then return end
    self.pending=nil
    local now=time.now()
    self.next_frame=now+FRAME
    self.cleanup_area=self.cleanup_area and self.cleanup_area:combine(r) or r:copy()
    -- Never narrow an unrelated repaint, e.g. a dialog being dismissed.
    if UI._dirty and not UI._dirty[self] and UI:getTopmostVisibleWidget()==self then
        self.frame=r
    end
    UI:setDirty(self,"fast",r)
    local stats=self.stats
    stats.frames=stats.frames+1
    stats.pixels=stats.pixels+r.w*r.h
    stats.wait=max(stats.wait,now-self.queued_at)
end

function Canvas:finishStroke()
    if not self.active then return end
    self.active=nil
    if self.pending then
        UI:unschedule(self.flush)
        UI:nextTick(self.flush)
    end
    -- Debounce the grayscale cleanup across a series of short strokes.
    UI:scheduleIn(.35,self.cleanup)
end

function Canvas:cancelInk()
    UI:unschedule(self.flush)
    UI:unschedule(self.cleanup)
    self.active,self.down,self.pen_slot,self.pass_slot=nil,nil,nil,nil
    self.next_frame,self.frame,self.pending,self.cleanup_area=nil,nil,nil,nil
    self.stats=nil
end

function Canvas:label(text,x,y,w,h,size,bold,col)
    local tw=TextWidget:new{text=text,face=Font:getFace("cfont",size),bold=bold,
        fgcolor=col or black,max_width=w-8,padding=0}
    local sz=tw:getSize()
    tw:paintTo(self.buf,x+floor((w-sz.w)/2),y+floor((h-sz.h)/2))
    tw:free()
end
function Canvas:button(x,y,w,h,title,active,callback)
    local line=max(1,round(self.u*1.25))
    self.buf:paintRect(x,y,w,h,active and black or white)
    self.buf:paintBorder(x,y,w,h,line,black)
    self:label(title,x,y,w,h,16,true,active and white or black)
    self.buttons[#self.buttons+1]={x=x,y=y,w=w,h=h,title=title,callback=callback}
end
function Canvas:row(y,items)
    local gap=round(6*self.u)
    local units=0
    for _,it in ipairs(items) do units=units+(it[4] or 1) end
    local length=self.dimen.w-2*self.margin-(#items-1)*gap
    local x,total=self.margin,0
    for i,it in ipairs(items) do
        total=total+(it[4] or 1)
        local right=self.margin+round(length*total/units)+(i-1)*gap
        if it[3] then self:button(x,y,right-x,self.bh,it[1],it[2],it[3])
        else self:label(it[1],x,y,right-x,self.bh,25,true) end
        x=right+gap
    end
end
function Canvas:controls()
    local p,u,h,w=self.page,self.u,self.dimen.h,self.dimen.w
    self.buttons={}
    self:row(self.margin,{
        {"Inkseed",false,nil,1.12},
        {"Edit text",false,function() self.edit(self) end},
        {"Save draft",true,function() self:saveDraft(false) end,1.18},
        {"Save PDF",false,function() self:chooseSave() end,1.06},
        {"Close",false,function() self:onBack() end,.86},
    })
    local choices={}
    for _,size in ipairs({35,45,55,70}) do
        choices[#choices+1]={size.."%",p.percent==size,function()
            if p.percent~=size then p.percent=size self:change() end
        end}
    end
    choices[#choices+1]={p.square and "Square" or "Round",false,function()
        p.square=not p.square self:change()
    end,1.48}
    choices[#choices+1]={"Guides",p.guides,function()
        p.guides=not p.guides self:change()
    end,1.45}
    self:row(self.margin+self.bh+round(9*u),choices)
    local pens={}
    for i,tool in ipairs(tools) do
        pens[#pens+1]={tool,p.pen==i,function() if p.pen~=i then p.pen=i p.changed=true self:toolbar() end end}
    end
    pens[#pens+1]={"Undo",false,function() self:move(p.strokes,p.redo) end}
    pens[#pens+1]={"Redo",false,function() self:move(p.redo,p.strokes) end}
    local bottom=h-self.margin-self.bh
    self:row(bottom,pens)
    local msg=p.percent<50 and "Small centers may be hard to scan. Test before sharing."
        or "Draw between the dots. White centers and square patterns stay clear."
    self:label(msg,0,bottom-round(40*u),w,round(34*u),15,false,BB.COLOR_GRAY_4)
    local y=2*self.bh+self.margin+round(17*u)
    local one_line=p.text:gsub("%s+"," ")
    if p.draft_name then one_line=p.draft_name.."   ·   "..one_line end
    self:label(one_line,0,y,w,round(30*u),15,false,BB.COLOR_GRAY_4)
end
function Canvas:toolbar()
    self:controls()
    UI:setDirty(self,"ui",Geom:new{x=0,y=self.dimen.h-self.margin-self.bh,w=self.dimen.w,h=self.bh})
end
function Canvas:redraw()
    self:cancelInk()
    self.buf:fill(white)
    self:controls()
    self.ink=Ink.new(self.buf,self.x0,self.y0,self.step,self.page)
    for _,s in ipairs(self.page.strokes) do
        for i=1,#s,2 do self.ink:segment(s,i) end
    end
    UI:setDirty(self,"ui",self.dimen)
end
function Canvas:change()
    self.page.changed=true
    self:redraw()
end
function Canvas:move(from,to)
    if #from==0 then return end
    to[#to+1]=table.remove(from)
    self:change()
end
function Canvas:layout()
    if self.buf then self.buf:free() end
    local w,h=Device.screen:getWidth(),Device.screen:getHeight()
    self.dimen=Geom:new{x=0,y=0,w=w,h=h}
    self.buf=BB.new(w,h,BB.TYPE_BB8)
    local u=min(w,h)/600
    self.u,self.margin,self.bh=u,round(13*u),round(44*u)
    local space=h-3*self.bh-2*self.margin-round(87*u)
    self.step=max(2,floor(min(w,space)/(self.page.n+8)))
    local side=self.step*self.page.n
    self.x0=floor((w-side)/2)
    self.y0=self.margin+2*self.bh+round(47*u)+floor((space-side)/2)
    self.x1,self.y1=self.x0+side-1,self.y0+side-1
    self:redraw()
end
function Canvas:init()
    self.key_events.Back={{"Back"},{"Esc"}}
    self.flush=function() self:flushInk() end
    self.cleanup=function()
        if self.cleanup_area then
            UI:setDirty(nil,"ui",self.cleanup_area)
            local s=self.stats
            logger.dbg("Inkseed: samples",s.samples,"frames",s.frames,
                "requested pixels",s.pixels,"max queue ms",time.to_ms(s.wait))
        end
        self.cleanup_area,self.stats=nil,nil
    end
    self:layout()
end
function Canvas:onShow()
    local input=Device.input
    -- KOReader has one callback slot. Leave other consumers in charge if busy.
    if input.registerStylusCallback and input.unregisterStylusCallback and not input.stylus_callback then
        self.stylus=function(device,slot) return self:onStylus(device,slot) end
        input:registerStylusCallback(self.stylus)
    end
end
function Canvas:onSetDimensions() self:layout() end
function Canvas:onSuspend()
    -- A suspended digitizer can lose the pen-up event.
    self:cancelInk()
end
function Canvas:onResume()
    UI:setDirty(self,"ui",self.dimen)
end
function Canvas:paintTo(bb,x,y)
    local r=self.frame
    self.frame=nil
    if not self.buf then return end
    if r and UI:getTopmostVisibleWidget()==self then
        bb:blitFrom(self.buf,x+r.x,y+r.y,r.x,r.y,r.w,r.h)
    else
        bb:blitFrom(self.buf,x,y,0,0,self.dimen.w,self.dimen.h)
    end
end
function Canvas:onCloseWidget()
    if self.stylus and Device.input.stylus_callback==self.stylus then
        Device.input:unregisterStylusCallback()
    end
    self.stylus=nil
    self:cancelInk()
    self.ink=nil
    if self.buf then self.buf:free() self.buf=nil end
end
function Canvas:saveDraft(leave)
    local p=self.page
    local input
    local function write(name)
        local ok,saved,err=pcall(Drafts.save,p,name)
        if not ok or not saved then
            UI:show(InfoMessage:new{text="Could not save draft.\n\n"..tostring(err or "Check available space and folder permissions.")})
            return
        end
        if input then UI:close(input) end
        if leave then UI:close(self,"full") else self:redraw() end
        self.on_saved()
        UI:show(InfoMessage:new{text="Draft saved\n"..p.draft_name,timeout=1.5})
    end
    if p.draft_name then write(p.draft_name) return end
    local default=os.date("Drawing %Y-%m-%d %H-%M-%S")
    local function submit()
        local name=input:getInputText():match("^%s*(.-)%s*$")
        write(name~="" and name or default)
    end
    input=InputDialog:new{
        title="Save draft",
        description="Choose a name, or leave it blank to use the date and time.",
        input_hint=default,
        buttons={{
            {text="Cancel",id="close",callback=function() UI:close(input) end},
            {text="Save",is_enter_default=true,callback=submit},
        }},
    }
    UI:show(input)
    input:onShowKeyboard()
end
function Canvas:onBack()
    if not self.page.changed then UI:close(self,"full") return true end
    local dialog
    dialog=ButtonDialog:new{
        title="Keep your editable changes?",
        buttons={
            {{text="Save draft and close",callback=function()
                UI:close(dialog)
                self:saveDraft(true)
            end}},
            {{text="Discard changes and close",callback=function()
                UI:close(dialog)
                UI:close(self,"full")
            end}},
            {{text="Keep drawing",callback=function() UI:close(dialog) end}},
        },
    }
    UI:show(dialog)
    return true
end
function Canvas:save(artwork)
    local ok,path,err=pcall(Page.save,self.page,artwork)
    if not ok or not path then
        UI:show(InfoMessage:new{text="Could not save PDF. Check your KOReader home folder and free space.\n"..tostring(err or path)})
        return
    end
    self.on_saved()
    UI:show(InfoMessage:new{text="PDF saved\n\n"..path.."\n\nScan the finished page with your phone to check it."})
end
function Canvas:chooseSave()
    if #self.page.strokes==0 then self:save(false) return end
    local dialog
    local function choose(art)
        UI:close(dialog)
        self:save(art)
    end
    dialog=ButtonDialog:new{
        title="Save a new PDF",
        buttons={
            {{text="Artwork with ink, without guides",callback=function() choose(true) end}},
            {{text=self.page.guides and "Blank stencil with guides" or "Blank stencil without guides",callback=function() choose(false) end}},
            {{text="Cancel",callback=function() UI:close(dialog) end}},
        },
    }
    UI:show(dialog)
end

function Canvas:point(pos)
    if not pos or not self.active then return end
    local s=self.active
    local x=clamp((pos.x-self.x0)/self.step,0,self.page.n)
    local y=clamp((pos.y-self.y0)/self.step,0,self.page.n)
    if #s>0 and s[#s-1]==x and s[#s]==y then return end
    s[#s+1]=x
    s[#s+1]=y
    self.stats.samples=self.stats.samples+1
    self:queueInk(self.ink:segment(s,#s-1))
end

function Canvas:begin(pos,eraser)
    if not pos or pos.x<self.x0 or pos.y<self.y0 or pos.x>self.x1 or pos.y>self.y1 then return end
    UI:unschedule(self.cleanup)
    self.stats=self.stats or {samples=0,frames=0,pixels=0,wait=0}
    self.next_frame=nil -- show the first contact on the very next UI tick
    local p=self.page
    local pen=eraser and 4 or p.pen
    self.active={width=widths[pen],erase=pen==4}
    p.strokes[#p.strokes+1]=self.active
    p.redo={}
    p.changed=true
    self:point(pos)
    return true
end

-- This runs before gesture detection. Capture a whole contact or none of it:
-- a pen that started on a button must still deliver its release to KOReader.
function Canvas:onStylus(input,slot)
    local up=not slot.id or slot.id<0
    if self.pass_slot==slot.slot then
        if up then self.pass_slot=nil end
        return false
    end
    if UI:getTopmostVisibleWidget()~=self or up then
        if self.pen_slot==slot.slot then
            self.pen_slot=nil
            self:finishStroke()
            return true
        end
        if not up then self.pass_slot=slot.slot end
        return false
    end
    -- KOReader also routes the pen slot by number. A multi-finger touch
    -- can share that number without being a Wacom tool.
    if input.wacom_protocol and slot.tool~=PEN and slot.tool~=ERASER and slot.tool~=HIGHLIGHTER then
        return false
    end
    if not slot.x or not slot.y then return self.pen_slot==slot.slot end
    -- KOReader reuses slot tables. Transform a copy through its normal
    -- coordinate hooks, including landscape and upside-down rotation.
    local event={ges="touch",pos=Geom:new{x=slot.x,y=slot.y},time=slot.timev}
    input:gestureAdjustHook(event)
    local pos=input.gesture_detector:adjustGesCoordinate(event).pos
    if self.pen_slot then
        if self.pen_slot~=slot.slot then return false end
        self:point(pos)
    else
        self:finishStroke()
        self.down=nil
        if not self:begin(pos,slot.tool==ERASER) then
            self.pass_slot=slot.slot
            return false
        end
        self.pen_slot=slot.slot
        -- Consumed pen frames don't produce KOReader gesture events.
        UI.event_hook:execute("InputEvent")
    end
    return true
end

function Canvas:onGesture(ev)
    if self.pen_slot then return true end
    local g,pos=ev.ges,ev.pos
    if g=="tap" and pos and not self.active then
        for _,b in ipairs(self.buttons) do
            if pos.x>=b.x and pos.x<b.x+b.w and pos.y>=b.y and pos.y<b.y+b.h then
                b.callback()
                return true
            end
        end
    end
    -- Keep finger controls usable, but on Wacom tablets only the pen draws.
    local input=Device.input
    if input.wacom_protocol and self.stylus and input.stylus_callback==self.stylus then return true end

    -- Gesture fallback for older KOReader versions and non-pen devices.
    if g=="touch" then
        self:finishStroke()
        self.down=pos
        self:begin(pos)
    elseif g=="tap" then
        if not self.active then self:begin(pos) end
        self:finishStroke()
        self.down=nil
    elseif g=="pan" or g=="hold_pan" or g=="hold" then
        if not self.active then self:begin(self.down or ev.start_pos or pos) end
        self:point(pos)
    else
        if g=="swipe" or g=="multiswipe" then
            if not self.active then self:begin(self.down or pos) end
            self:point(ev.end_pos)
        elseif g=="pan_release" or g=="hold_release" then
            self:point(ev.end_pos or pos)
        end
        self:finishStroke()
        self.down=nil
    end
    return true
end
return Canvas
