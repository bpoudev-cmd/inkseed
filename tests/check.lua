-- Run through tools/test.py in two fresh LuaJIT processes with an isolated home.
require("setupkoenv")
local root, home, phase = assert(arg[1]), assert(arg[2]), assert(arg[3])
package.path = home .. "/inkseed.koplugin/?.lua;" .. package.path
package.loaded["apps/filemanager/filemanagerutil"] = {
    getHomeFolder = function() return home end,
}
local Page = require("inkseed_page")
local Drafts = require("inkseed_drafts")
local name = "Løv"
local function read(path)
    local f = assert(io.open(path,"rb"))
    local data = assert(f:read("*a"))
    assert(f:close())
    return data
end
local function write(path, data)
    local f = assert(io.open(path,"wb"))
    assert(f:write(data))
    assert(f:close())
end

for _,file in ipairs({"_meta","main","inkseed_canvas","inkseed_ink","inkseed_drafts","inkseed_page"}) do
    assert(loadfile(home .. "/inkseed.koplugin/" .. file .. ".lua"))
end

if phase == "create" then
    assert(not Page.encode("  "))
    assert(not Page.encode(string.rep("x",251)))
    assert(Page.encode(string.rep("x",250)))
    local example = dofile(root .. "/tests/example.lua")
    for _,art in ipairs({false,true}) do
        local path = assert(Page.save(example,art))
        local bytes = read(path)
        assert(bytes:sub(1,8) == "%PDF-1.4" and bytes:sub(-6) == "%%EOF\n")
        local offset = tonumber(bytes:match("startxref%s+(%d+)"))
        assert(bytes:sub(offset+1,offset+4) == "xref")
    end
    local p = assert(Page.encode("Grøn ø · Æble"))
    p.strokes = {{width=.145,erase=false, 3,10, 5,12, 9,10},
                 {width=.62,erase=true, 4,11, 5,12}}
    p.redo = {{width=.075,erase=false, 8,8, 12,13}}
    p.pen,p.square,p.guides,p.percent = 3,true,false,45
    assert(not Drafts.save(p,"../outside"))
    assert(Drafts.save(p,name))
    assert(not Drafts.save(example,name))
    write(home .. "/expected.pdf", Page.pdf(p,true))
elseif phase == "resume" then
    local items = Drafts.list()
    assert(#items == 1 and items[1].name == name)
    local p = assert(Drafts.load(name))
    assert(p.text == "Grøn ø · Æble" and p.square and not p.guides)
    assert(p.percent == 45 and p.pen == 3 and #p.strokes == 2)
    assert(p.strokes[2].erase and #p.redo == 1)
    assert(Page.pdf(p,true) == read(home .. "/expected.pdf"))
    p.strokes[3] = table.remove(p.redo)
    assert(Drafts.save(p,name))
    assert(#assert(Drafts.load(name)).strokes == 3)
    -- Corrupt only the synthetic test file. Recovery should restore the first save.
    write(home .. "/Inkseed/Drafts/" .. name .. ".inkseed.json", "{")
    local recovered = assert(Drafts.load(name))
    assert(recovered.recovered and #recovered.strokes == 2)
    assert(Drafts.save(recovered,name))
    assert(not assert(Drafts.load(name)).recovered)
else
    error("Unknown test phase")
end
print("Passed",phase)
