-- Rasterize into a private, unrotated BB8. Only KOReader blits to the screen.
local BB = require("ffi/blitbuffer")
local ffi = require("ffi")
local Ink = {}
Ink.__index = Ink
local min,max,floor,ceil = math.min,math.max,math.floor,math.ceil
local function round(x) return floor(x+.5) end
local white,black = BB.COLOR_WHITE,BB.COLOR_BLACK
-- A temporary value distinct from every stencil color, including white.
local OPEN = 1

-- Cache each circular brush as a list of half-widths, one per scanline.
local brushes = {}
local function brush(r)
    if not brushes[r] then
        local rows = {}
        for dy=-r,r do rows[dy]=floor(math.sqrt(r*r-dy*dy)) end
        brushes[r]=rows
    end
    return brushes[r]
end

local function circle(buf,x,y,r,color)
    for dy,half in pairs(brush(r)) do
        buf:paintRect(x-half,y+dy,2*half+1,1,color)
    end
end

function Ink.new(buf,x0,y0,step,page)
    assert(buf:getType()==BB.TYPE_BB8 and buf:getRotation()==0)
    local side=step*page.n
    local stride=tonumber(buf.stride)
    local self=setmetatable({
        buf=buf, stride=stride, step=step, x0=x0, y0=y0,
        left=max(0,x0), top=max(0,y0),
        right=min(buf.w-1,x0+side-1), bottom=min(buf.h-1,y0+side-1),
        mask=ffi.new("uint8_t[?]",stride*buf.h),
    },Ink)
    buf:paintRect(x0,y0,side,side,BB.Color8(OPEN))
    local radius=max(1,floor(step*page.percent/200))
    for i=1,page.n do
        local left=x0+(i-1)*step
        local x=left+floor(step/2)
        for j=1,page.n do
            local top=y0+(j-1)*step
            local y=top+floor(step/2)
            local v=page.grid[i][j]
            if math.abs(v)==2 then
                buf:paintRect(left,top,step,step,v>0 and black or white)
            elseif v>0 then
                if page.square then
                    buf:paintRect(x-radius,y-radius,2*radius,2*radius,black)
                else
                    circle(buf,x,y,radius,black)
                end
            else
                circle(buf,x,y,max(1,floor(.245*step)),white)
                if page.guides then
                    buf:paintCircle(x,y,max(1,round(.13*step)),BB.COLOR_GRAY,max(1,round(.045*step)))
                end
            end
        end
    end
    -- Freeze the protection mask before adding any ink. The live path never
    -- redraws QR cells, even for an eraser sweeping across a finder pattern.
    local pixels=ffi.cast("uint8_t*",buf.data)
    for y=self.top,self.bottom do
        local row=y*stride
        for offset=row+self.left,row+self.right do
            if pixels[offset]==OPEN then
                self.mask[offset]=1
                pixels[offset]=255
            end
        end
    end
    return self
end

-- Use the same interpolated disks for live ink, undo/redo and reopened drafts.
-- Return the inclusive bounds of the new segment, clipped to our BB8.
function Ink:segment(s,i)
    local k=max(1,i-2)
    local x,y=self.x0+round(s[k]*self.step),self.y0+round(s[k+1]*self.step)
    local x2,y2=self.x0+round(s[i]*self.step),self.y0+round(s[i+1]*self.step)
    local dx,dy=x2-x,y2-y
    local r=max(1,round(s.width*self.step/2))
    local count=max(1,ceil(math.sqrt(dx*dx+dy*dy)/max(1,r*.55)))
    local rows,mask=brush(r),self.mask
    local pixels,stride=ffi.cast("uint8_t*",self.buf.data),self.stride
    local color=s.erase and 255 or 0
    -- The previous sample already stamped the start of this segment.
    for j=1,count do
        local cx,cy=x+round(dx*j/count),y+round(dy*j/count)
        for sy=max(self.top,cy-r),min(self.bottom,cy+r) do
            local half=rows[sy-cy]
            local row=sy*stride
            for offset=row+max(self.left,cx-half),row+min(self.right,cx+half) do
                if mask[offset]==1 then pixels[offset]=color end
            end
        end
    end
    return max(self.left,min(x,x2)-r), max(self.top,min(y,y2)-r),
           min(self.right,max(x,x2)+r), min(self.bottom,max(y,y2)+r)
end

return Ink
