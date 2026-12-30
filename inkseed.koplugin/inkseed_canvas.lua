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

local Canvas = InputContainer:extend{
    name="InkseedCanvas", covers_fullscreen=true, disable_double_tap=true,
}
local white,black=BB.COLOR_WHITE,BB.COLOR_BLACK
local min,max,floor,ceil=math.min,math.max,math.floor,math.ceil
local function round(x) return floor(x+.5) end
local function clamp(v,a,b) return max(a,min(b,v)) end
local tools={"Fine","Pen","Bold","Eraser"}
local widths={.075,.145,.28,.62}

-- Filled disks using horizontal spans. Optional limits clip even wide strokes.
local function disk(bb,x,y,r,color,lo,top,hi,bottom)
    local r2=r*r
    for dy=max(-r,top-y),min(r,bottom-y) do
        local half=floor(math.sqrt(r2-dy*dy))
        local left,right=max(lo,x-half),min(hi,x+half)
        if right>=left then bb:paintRect(left,y+dy,right-left+1,1,color) end
    end
end
function Canvas:dot(x,y,r,c)
    disk(self.buf,x,y,r,c,self.x0,self.y0,self.x1,self.y1)
end
function Canvas:protect(xa,ya,xb,yb)
    local p,step=self.page,self.step
    for i=max(1,floor(xa)+1),min(p.n,floor(xb)+1) do
        local left=self.x0+(i-1)*step
        local x=left+floor(step/2)
        for j=max(1,floor(ya)+1),min(p.n,floor(yb)+1) do
            local top=self.y0+(j-1)*step
            local y=top+floor(step/2)
            local v=p.grid[i][j]
            if math.abs(v)==2 then
                self.buf:paintRect(left,top,step,step,v>0 and black or white)
            elseif v>0 then
                local r=max(1,floor(step*p.percent/200))
                if p.square then self.buf:paintRect(x-r,y-r,2*r,2*r,black)
                else self:dot(x,y,r,black) end
            else
                self:dot(x,y,max(1,floor(.245*step)),white)
                if p.guides then
                    self.buf:paintCircle(x,y,max(1,round(.13*step)),BB.COLOR_GRAY, max(1,round(.045*step)))
                end
            end
        end
    end
end
function Canvas:segment(s,i,live)
    local k=max(1,i-2)
    local a,b,c,d=s[k],s[k+1],s[i],s[i+1]
    local step=self.step
    local x,y=round(a*step),round(b*step)
    local dx,dy=round(c*step)-x,round(d*step)-y
    local radius=max(1,round(s.width*step/2))
    local count=max(1,ceil(math.sqrt(dx*dx+dy*dy)/max(1,radius*.55)))
    local color=s.erase and white or black
    for j=0,count do
        self:dot(self.x0+x+round(dx*j/count),self.y0+y+round(dy*j/count),radius,color)
    end
    if live then
        local margin=(radius+2)/step
        local xa,ya,xb,yb=min(a,c)-margin,min(b,d)-margin,max(a,c)+margin,max(b,d)+margin
        self:protect(xa,ya,xb,yb)
        local x0,y0=self.x0+floor(xa*step),self.y0+floor(ya*step)
        UI:setDirty(self,"fast",Geom:new{x=x0,y=y0,w=ceil((xb-xa)*step)+2,h=ceil((yb-ya)*step)+2})
    end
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
    self.buf:fill(white)
    self:controls()
    for _,s in ipairs(self.page.strokes) do
        for i=1,#s,2 do self:segment(s,i,false) end
    end
    self:protect(0,0,self.page.n,self.page.n)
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
    self.active=nil
    self:redraw()
end
function Canvas:init()
    self.key_events.Back={{"Back"},{"Esc"}}
    self:layout()
end
function Canvas:onSetDimensions() self:layout() end
function Canvas:paintTo(bb,x,y)
    if self.buf then bb:blitFrom(self.buf,x,y,0,0,self.dimen.w,self.dimen.h) end
end
function Canvas:onCloseWidget()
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
    self:segment(s,#s-1,true)
end
function Canvas:begin(pos)
    if not pos or pos.x<self.x0 or pos.y<self.y0 or pos.x>self.x1 or pos.y>self.y1 then return end
    local p=self.page
    self.active={width=widths[p.pen],erase=p.pen==4}
    p.strokes[#p.strokes+1]=self.active
    p.redo={}
    p.changed=true
    self:point(pos)
end
function Canvas:onGesture(ev)
    local g,pos=ev.ges,ev.pos
    if g=="touch" then
        self.active=nil
        self.down=pos
    elseif g=="tap" then
        self.down=nil
        self.active=nil
        if not pos then return true end
        for _,b in ipairs(self.buttons) do
            if pos.x>=b.x and pos.x<b.x+b.w and pos.y>=b.y and pos.y<b.y+b.h then
                b.callback()
                return true
            end
        end
        self:begin(pos)
        self.active=nil
    elseif g=="pan" or g=="hold_pan" or g=="hold" then
        if not self.active then self:begin(self.down or ev.start_pos or pos) end
        self:point(pos)
    elseif g=="pan_release" or g=="hold_release" or g=="swipe" or g=="multiswipe" then
        local swipe=g=="swipe" or g=="multiswipe"
        if not self.active and swipe then self:begin(self.down or pos) end
        self:point(ev.end_pos or (not swipe and pos or nil))
        self.active,self.down=nil,nil
    else
        self.active,self.down=nil,nil
    end
    return true
end
return Canvas
