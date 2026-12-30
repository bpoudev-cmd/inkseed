local UI = require("ui/uimanager")
local InputDialog = require("ui/widget/inputdialog")
local InfoMessage = require("ui/widget/infomessage")
local ConfirmBox = require("ui/widget/confirmbox")
local ButtonDialog = require("ui/widget/buttondialog")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local Page = require("inkseed_page")
local Canvas = require("inkseed_canvas")
local Drafts = require("inkseed_drafts")
local Inkseed = WidgetContainer:extend{name="inkseed"}

function Inkseed:init()
    self.ui.menu:registerToMainMenu(self)
end
function Inkseed:addToMainMenu(menu)
    menu.inkseed={
        text="Inkseed · QR drawing",
        sorting_hint="tools",
        callback=function() self:chooseDrawing() end,
    }
end

function Inkseed:chooseDrawing()
    local ok,items=pcall(Drafts.list)
    if not ok then
        UI:show(InfoMessage:new{text="Cannot list drafts. Check the Inkseed/Drafts folder in your KOReader home."})
        return
    end
    if #items==0 then self:editText() return end
    local dialog
    local rows={{{text="New drawing",callback=function()
        UI:close(dialog)
        self:editText()
    end}}}
    for _,item in ipairs(items) do
        local name=item.name
        rows[#rows+1]={{text=name.."   ·   "..os.date("%d %b %Y  %H:%M",item.time),
            callback=function()
                local loaded,page,err=pcall(Drafts.load,name)
                if not loaded or not page then
                    UI:show(InfoMessage:new{text=err or "Could not read the selected draft."})
                    return
                end
                UI:close(dialog)
                self:openCanvas(page)
                if page.recovered then
                    UI:show(InfoMessage:new{text="The latest draft was unreadable. Opened the previous save. Tap Save draft to keep this version."})
                end
            end}}
    end
    rows[#rows+1]={{text="Cancel",callback=function() UI:close(dialog) end}}
    dialog=ButtonDialog:new{title="Inkseed · Open a draft",buttons=rows}
    UI:show(dialog)
end

function Inkseed:openCanvas(page)
    UI:show(Canvas:new{
        page=page,
        edit=function(canvas) self:editText(canvas) end,
        on_saved=function()
            if self.ui.file_chooser then self.ui.file_chooser:refreshPath() end
        end,
    },"full")
end
function Inkseed:editText(canvas)
    local current=canvas and canvas.page
    local input
    local function generate()
        local value=input:getInputText()
        if current and value==current.text then UI:close(input) return end
        local p,err=Page.encode(value)
        if not p then UI:show(InfoMessage:new{text=err}) return end
        local function apply()
            if current then
                p.percent,p.guides,p.square=current.percent,current.guides,current.square
            end
            p.changed=true
            UI:close(input)
            if canvas then canvas.page=p canvas:layout()
            else self:openCanvas(p) end
        end
        if current and (#current.strokes>0 or #current.redo>0 or current.draft_name) then
            UI:show(ConfirmBox:new{
                text="Changing the message starts a new drawing. Any unsaved changes will be lost. Saved drafts and PDFs stay unchanged.",
                ok_text="Start new",cancel_text="Cancel",ok_callback=apply,
            })
        else apply() end
    end
    input=InputDialog:new{
        title="Inkseed · QR drawing",
        input=current and current.text or "",
        description="Short text leaves more space for drawing. Use the full address for a link.",
        input_hint="Text or https://…",
        allow_newline=true,
        buttons={{
            {text="Cancel",id="close",callback=function() UI:close(input) end},
            {text="Clear",callback=function() input:setInputText("") end},
            {text="Create",callback=generate},
        }},
    }
    UI:show(input)
    input:onShowKeyboard()
end
return Inkseed
