-- Tiny sample drawn using Inkseed's own stroke format. All distances are QR cells.
local Page=require("inkseed_page")
local p=assert(Page.encode("Draw me in ink"))
local function draw(width,xy)
    local s={width=width,erase=false}
    for i=0,18 do
        local x,y=xy(i/18)
        s[#s+1]=x
        s[#s+1]=y
    end
    p.strokes[#p.strokes+1]=s
end
local function leaf(x,y,angle)
    local dx,dy=math.cos(angle),math.sin(angle)
    for side=-1,1,2 do
        draw(.064,function(t)
            local length=t*.74
            local bend=math.sin(t*math.pi)*(.14*side+.065)
            return x+dx*length-dy*bend,y+dy*length+dx*bend
        end)
    end
end
for x,col in ipairs(p.grid) do
    for y,v in ipairs(col) do
        if v==1 then
            local a,b=x-.5,y-.5
            local k=(x*31+y*47+x*y*3)%17
            if k%4==0 then
                draw(.055,function(t)
                    local theta=t*math.pi*2
                    local r=.39+.066*math.sin(6*theta)
                    return a+r*math.cos(theta),b+r*math.sin(theta)
                end)
            else
                local tilt=k%2==0 and 1 or -1
                leaf(a,b,tilt*.79+(k%5-2)*.12)
                if k%3==0 then leaf(a,b,tilt*.79+math.pi) end
            end
            if p.grid[x+1] and p.grid[x+1][y]==1 and k%3~=2 then
                draw(.094,function(t) return a+t,b+.18*math.sin(math.pi*t) end)
            end
            if col[y+1]==1 and k%3~=0 then
                draw(.09,function(t) return a-.16*math.sin(math.pi*t),b+t end)
            end
        end
    end
end
return p
