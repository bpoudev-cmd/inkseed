-- Editable local projects. Never execute files from the user's drawing folder.
local json = require("rapidjson")
local lfs = require("libs/libkoreader-lfs")
local ffiUtil = require("ffi/util")
local util = require("util")
local Drafts = {}
local suffix = ".inkseed.json"
local max_size = 32 * 1024 * 1024

local function folder()
    local home = require("apps/filemanager/filemanagerutil").getHomeFolder()
    return home:gsub("/+$","").."/Inkseed/Drafts"
end

local function validName(name)
    return type(name)=="string" and name:find("%S") and #name<=96
        and not name:find('[/\\:*?"<>|%c]') and not name:match("^%.") and not name:match("[%.%s]$")
end

function Drafts.list()
    local dir=folder()
    if not lfs.attributes(dir) then return {} end
    local items={}
    for file in lfs.dir(dir) do
        if file:sub(-#suffix)==suffix then
            local name=file:sub(1,-#suffix-1)
            local attr=lfs.attributes(dir.."/"..file)
            if validName(name) and attr and attr.mode=="file" then
                items[#items+1]={name=name,time=attr.modification}
            end
        end
    end
    table.sort(items,function(a,b)
        if a.time==b.time then return a.name<b.name end
        return a.time>b.time
    end)
    return items
end

-- A stroke mixes numeric and named keys in memory. Give coordinates their
-- own JSON array so the pen width and eraser flag survive serialization.
local function pack(lines)
    local result=json.array()
    for i,stroke in ipairs(lines) do
        local points={}
        for j=1,#stroke do points[j]=stroke[j] end
        result[i]={width=stroke.width,erase=stroke.erase,points=points}
    end
    return result
end
local function encode(p)
    return json.encode({
        version=1, text=p.text, grid=p.grid, percent=p.percent,
        square=p.square, guides=p.guides, pen=p.pen,
        strokes=pack(p.strokes), redo=pack(p.redo),
    })
end

local function array(t)
    assert(type(t)=="table")
    local length=#t
    for k in pairs(t) do
        assert(type(k)=="number" and k>=1 and k<=length and k%1==0)
    end
    return length
end
local function restore(lines,n)
    array(lines)
    local result={}
    for i,line in ipairs(lines) do
        local pts=line.points
        local count=array(pts)
        assert(count>=2 and count%2==0 and type(line.erase)=="boolean")
        assert(type(line.width)=="number" and line.width>0 and line.width<=1)
        for j=1,count do
            local v=pts[j]
            assert(type(v)=="number" and v>=0 and v<=n)
        end
        pts.width,pts.erase=line.width,line.erase
        result[i]=pts
    end
    return result
end

local function decode(data)
    local d=assert(json.decode(data))
    assert(d.version==1 and type(d.text)=="string" and #d.text<=250 and d.text:find("%S"))
    assert(type(d.guides)=="boolean" and type(d.square)=="boolean")
    assert(d.percent==35 or d.percent==45 or d.percent==55 or d.percent==70)
    assert(type(d.pen)=="number" and d.pen%1==0 and d.pen>=1 and d.pen<=4)
    -- Store the precise grid. A future encoder could choose a different mask.
    local n=array(d.grid)
    assert(n>=21 and n<=177 and (n-21)%4==0)
    for _,col in ipairs(d.grid) do
        assert(array(col)==n)
        for _,v in ipairs(col) do assert(v==1 or v==-1 or v==2 or v==-2) end
    end
    assert(d.grid[1][1]==2 and d.grid[2][2]==-2)
    return {text=d.text,n=n,grid=d.grid,percent=d.percent,pen=d.pen,
            square=d.square,guides=d.guides,strokes=restore(d.strokes,n),
            redo=restore(d.redo,n),changed=false}
end

local function read(path)
    local size=lfs.attributes(path,"size")
    if not size or size==0 or size>max_size then return end
    local file=io.open(path,"rb")
    if not file then return end
    local data=file:read("*a")
    file:close()
    if not data or #data~=size then return end
    local ok,page=pcall(decode,data)
    if ok then return page,data end
end

function Drafts.load(name)
    assert(validName(name))
    local path=folder().."/"..name..suffix
    local p=read(path)
    if not p then
        p=read(path..".bak")
        if not p then return nil,"Unable to open this draft. It may be damaged or from a newer version." end
        p.recovered=true
        p.changed=true
    end
    p.draft_name=name
    return p
end

-- Flush the temporary file before renaming it in the same directory.
-- Failed writes leave the previous version untouched.
local function replace(path,data)
    local tmp=path..".part"
    local file,err=io.open(tmp,"wb")
    if not file then return nil,err end
    local ok,msg=file:write(data)
    if ok then ok,msg=file:flush() end
    if ok then ok,msg=ffiUtil.fsyncOpenedFile(file) end
    local closed,why=file:close()
    if not ok or not closed then os.remove(tmp) return nil,msg or why end
    local renamed,reason=os.rename(tmp,path)
    if not renamed then os.remove(tmp) return nil,reason end
    ffiUtil.fsyncDirectory(path)
    return true
end
function Drafts.save(p,name)
    if not validName(name) then
        return nil,"Enter a short name without slashes or special filename characters (up to 96 UTF-8 bytes)."
    end
    local dir=folder()
    local ok,err=util.makePath(dir)
    if not ok then return nil,err end
    local path=dir.."/"..name..suffix
    if name~=p.draft_name and (lfs.attributes(path) or lfs.attributes(path..".bak")) then
        return nil,"There is already a draft with this name. Choose another name."
    end
    local data=encode(p)
    if #data>max_size then return nil,"This draft exceeds 32 MB. Save a PDF to keep your artwork." end
    if lfs.attributes(path) then
        local _,previous=read(path)
        if previous then
            ok,err=replace(path..".bak",previous)
            if not ok then return nil,err end
        elseif not p.recovered then
            return nil,"Cannot read the existing draft. Its file has been left untouched."
        end
    end
    ok,err=replace(path,data)
    if not ok then return nil,err end
    p.draft_name=name
    p.changed=false
    p.recovered=nil
    return true
end
return Drafts
