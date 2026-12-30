-- Inkseed. Coordinates are in QR cells, including for the freehand paths.
local Page = {}
function Page.encode(text)
    if not text or not text:find("%S") then return nil, "Enter a message or link." end
    if #text > 250 then return nil, "Please shorten the message to 250 UTF-8 bytes or less." end
    local ok, good, grid = pcall(function() return require("ffi/qrencode").qrcode(text, 4) end)
    if not ok or not good or type(grid) ~= "table" then
        return nil, "KOReader could not encode this text. Try a shorter message."
    end
    -- KOReader marks the standard patterns with ±2 and data cells with ±1.
    if grid[1][1] ~= 2 or grid[2][2] ~= -2 then
        return nil, "This KOReader version uses a different QR format."
    end
    return {text=text, grid=grid, n=#grid, percent=55, guides=true, square=false,
            strokes={}, redo={}, pen=2, changed=false}
end

local function f(n)
    return (string.format("%.4f",n):gsub("0+$",""):gsub("%.$",""))
end
local function xy(x,y) return f(x).." "..f(y) end
local function circle(x,y,r)
    local d = r * 0.55228475
    return table.concat({
        xy(x+r,y),"m",xy(x+r,y+d),xy(x+d,y+r),xy(x,y+r),"c",
        xy(x-d,y+r),xy(x-r,y+d),xy(x-r,y),"c",
        xy(x-r,y-d),xy(x-d,y-r),xy(x,y-r),"c",
        xy(x+d,y-r),xy(x+r,y-d),xy(x+r,y),"c h",
    }," ")
end

function Page.pdf(p, artwork)
    local n=p.n
    local unit=432/(n+8)
    local path={"q",f(unit).." 0 0 "..f(-unit).." "..xy(223.2-unit*n/2,297.6+unit*n/2).." cm",
                "0 0 "..n.." "..n.." re W n 1 J 1 j"}
    local function emit(s) path[#path+1]=s end
    if artwork then
        for _,s in ipairs(p.strokes) do
            local color=s.erase and "1" or "0"
            emit(color.." G "..color.." g "..f(s.width).." w")
            if #s==2 then
                emit(circle(s[1],s[2],s.width/2).." f")
            else
                emit(xy(s[1],s[2]).." m")
                for i=3,#s,2 do emit(xy(s[i],s[i+1]).." l") end
                emit("S")
            end
        end
    end
    -- Paint the protected centers and function patterns OVER the ink.
    -- Combine adjacent function squares into one fill per color to prevent seams.
    local white,black={},{}
    local size=p.percent/100
    emit("0.74 G 0.048 w")
    for x,col in ipairs(p.grid) do
        for y,v in ipairs(col) do
            local a,b=x-.5,y-.5
            if math.abs(v)==2 then
                local t=v>0 and black or white
                t[#t+1]=(x-1).." "..(y-1).." 1 1 re"
            elseif v>0 then
                if p.square then
                    emit("0 g "..xy(a-size/2,b-size/2).." "..xy(size,size).." re f")
                else
                    emit("0 g "..circle(a,b,size/2).." f")
                end
            elseif artwork then
                emit("1 g "..circle(a,b,.245).." f")
            elseif p.guides then
                emit(circle(a,b,.13).." S")
            end
        end
    end
    emit("1 g "..table.concat(white,"\n").." f")
    emit("0 g "..table.concat(black,"\n").." f")
    emit("Q\n")
    local body=table.concat(path,"\n")
    local objects={
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 446.4 595.2] /Resources << >> /Contents 4 0 R >>",
        "<< /Length "..#body.." >>\nstream\n"..body.."endstream",
    }
    local pdf="%PDF-1.4\n"
    local xref="xref\n0 5\n0000000000 65535 f \n"
    for i,obj in ipairs(objects) do
        xref=xref..string.format("%010d 00000 n \n",#pdf)
        pdf=pdf..i.." 0 obj\n"..obj.."\nendobj\n"
    end
    return pdf..xref.."trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n"..#pdf.."\n%%EOF\n"
end

function Page.save(p,artwork)
    local home=require("apps/filemanager/filemanagerutil").getHomeFolder()
    local dir=home:gsub("/+$","").."/Inkseed"
    local success,err=require("util").makePath(dir)
    if not success then return nil,err end
    local lfs=require("libs/libkoreader-lfs")
    local base=dir..os.date("/Inkseed-%Y%m%d-%H%M%S")..(artwork and "-art" or "-stencil")
    local path,i=base..".pdf",1
    while lfs.attributes(path) or lfs.attributes(path..".part") do
        i=i+1
        path=base.."-"..i..".pdf"
    end
    local pdf=Page.pdf(p,artwork)
    local tmp=path..".part"
    local file,why=io.open(tmp,"wb")
    if not file then return nil,why end
    local wrote,msg=file:write(pdf)
    local closed,issue=file:close()
    if not wrote or not closed then os.remove(tmp) return nil,msg or issue end
    local done,reason=os.rename(tmp,path)
    if not done then os.remove(tmp) return nil,reason end
    return path
end
return Page
