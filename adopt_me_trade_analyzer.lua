    -- V11.7.78: responsive trade dashboard and mobile navigation. Based on 11.7.77.
local amSource = [====[
repeat task.wait() until game:IsLoaded()

--============================================================
-- SERVICES
--============================================================

local Players =
    game:GetService("Players")

local RS =
    game:GetService("ReplicatedStorage")

local HttpService =
    game:GetService("HttpService")

local UIS =
    game:GetService("UserInputService")

local TextChatService =
    game:GetService("TextChatService")

local TeleportService =
    game:GetService("TeleportService")

local MarketplaceService =
    game:GetService("MarketplaceService")

local LocalPlayer =
    Players.LocalPlayer

local PlayerGui

local ENV =
    type(getgenv) == "function"
    and getgenv()
    or _G


--============================================================
-- VERSION
--============================================================

local VERSION =
    "11.7.78"

local GUI_NAME =
    "AdoptMeTradeAnalyzerV11720"

local BOOT_NAME =
    "AM_ANALYZER_BOOT_V11720"


print(
    "[AM V" .. VERSION .. "] BOOT"
)

print(
    "[AM V" .. VERSION .. "] NORMAL TRADE + OUR 3 STAR PETS: DEMAND 15/20/25, ITEMS 20 (0.15pp TOLERANCE)"
)


--============================================================
-- GUI PARENT
--============================================================

-- Ordinary player UI avoids protected gethui/CoreGui instances in workers.
-- Resolve the parent after PlayerGui has loaded, below.
local GuiParent


--============================================================
-- REMOVE OLD GUI
--============================================================

local Runtime = {active = true, jobs = {}, connections = {}, cleanups = {}, bootStatus = "BOOTING"}
do
    local nativeTask = task
    Runtime.nativeTask = nativeTask
    local key = "__AM_ANALYZER_RUNTIME"
    local previous = ENV[key]
    if type(previous) == "table" and type(previous.stop) == "function" then
        -- A legacy stop implementation may suspend before deactivation.
        -- Never let it hold the new boot or keep ordinary old jobs active.
        local closing=coroutine.create(previous.stop)
        coroutine.resume(closing,"replaced by a new analyzer")
        previous.active=false
        if coroutine.status(closing)~="dead" then
            if type(nativeTask.cancel)=="function" then pcall(nativeTask.cancel,closing) end
            if coroutine.status(closing)~="dead" and type(coroutine.close)=="function" then pcall(coroutine.close,closing) end
        end
        for oldThread in pairs(previous.jobs or {}) do
            if oldThread~=coroutine.running() and coroutine.status(oldThread)~="dead" then
                if type(nativeTask.cancel)=="function" then pcall(nativeTask.cancel,oldThread) end
                if coroutine.status(oldThread)~="dead" and type(coroutine.close)=="function" then pcall(coroutine.close,oldThread) end
            end
        end
    end
    local legacyCancellation=ENV.__AM_ANALYZER_CANCELLATION
    local supportedCancellation=legacyCancellation and (legacyCancellation.version==70 or legacyCancellation.version==71)
        and legacyCancellation.botOwned==true and type(legacyCancellation.tick)=="function"
        and type(legacyCancellation.owners)=="table" and type(legacyCancellation.jobs)=="table"
    if legacyCancellation and not supportedCancellation then
        -- Quarantine the old unbounded tick while the new modules boot.
        legacyCancellation.quarantined=true
        legacyCancellation.tick=function() end
    end
    ENV[key] = Runtime
    Runtime.initializingThread = coroutine.running()
    function Runtime.alive()
        return Runtime.active and ENV[key] == Runtime
    end
    function Runtime.stop(reason)
        if not Runtime.active then return end
        -- Revoke automation before reading state, cancelling acceptance or
        -- touching any user-supplied/filesystem API.
        Runtime.active,Runtime.stopping=false,true
        local function withoutWaiting(fn,...)
            local thread=coroutine.create(fn)
            local ok,value=coroutine.resume(thread,...)
            if coroutine.status(thread)~="dead" then
                if type(nativeTask.cancel)=="function" then pcall(nativeTask.cancel,thread) end
                if coroutine.status(thread)~="dead" and type(coroutine.close)=="function" then pcall(coroutine.close,thread) end
                return false
            end
            return ok,value
        end
        local function cancel(thread)
            if type(thread)~="thread" or thread==coroutine.running() then return end
            if Runtime.cancelBounded then withoutWaiting(Runtime.cancelBounded,thread)
            elseif coroutine.status(thread)~="dead" then
                if type(nativeTask.cancel)=="function" then pcall(nativeTask.cancel,thread) end
                if coroutine.status(thread)~="dead" and type(coroutine.close)=="function" then pcall(coroutine.close,thread) end
            end
        end
        local initializing=Runtime.initializingThread
        Runtime.initializingThread=nil
        cancel(initializing)
        for thread in pairs(Runtime.jobs) do cancel(thread) end
        table.clear(Runtime.jobs)
        -- This independent barrier owns its own cancellable jobs and may
        -- continue only to remove acceptance from the same original trade.
        if Runtime.beginAcceptanceCancellation then withoutWaiting(Runtime.beginAcceptanceCancellation,reason or "stopped") end
        if Runtime.flow then withoutWaiting(Runtime.flow.stop,reason or "stopped") end
        for _,connection in ipairs(Runtime.connections) do
            withoutWaiting(function() connection:Disconnect() end)
        end
        table.clear(Runtime.connections)
        if Runtime.releaseFileWriters then withoutWaiting(Runtime.releaseFileWriters) end
        local function finalWrite(fn)
            withoutWaiting(function()
                Runtime.shutdownWriter=coroutine.running()
                local ok,why=pcall(fn)
                Runtime.shutdownWriter=nil
                if not ok then error(why,0) end
            end)
            Runtime.shutdownWriter=nil
        end
        if Runtime.flushSettings then finalWrite(Runtime.flushSettings) end
        for _,cleanup in ipairs(Runtime.cleanups) do finalWrite(cleanup) end
        table.clear(Runtime.cleanups)
        Runtime.shutdownWriter,Runtime.stopping=nil,false
        for _,object in pairs({Runtime.gui,Runtime.boot}) do
            if object then withoutWaiting(function() object:Destroy() end) end
        end
        if ENV[key]==Runtime then
            if game and ENV.__AM_ANALYZER_TELEPORT_BOOT==tostring(game.JobId)..":"..tostring(game.PlaceId) then
                ENV.__AM_ANALYZER_TELEPORT_BOOT=nil
            end
            ENV[key]=nil
        end
    end

    function Runtime.connect(signal, callback)
        local connection = signal:Connect(function(...)
            if Runtime.alive() then return callback(...) end
        end)
        Runtime.connections[#Runtime.connections + 1] = connection
        return connection
    end
    local function launch(method, delay, fn, ...)
        local args = table.pack(...)
        local function run()
            local ok, err = pcall(function()
                if Runtime.alive() then fn(table.unpack(args, 1, args.n)) end
            end)
            Runtime.jobs[coroutine.running()] = nil
            if not ok then error(err, 0) end
        end
        local thread
        if delay ~= nil then thread = nativeTask.delay(delay, run)
        else thread = nativeTask[method](run) end
        if type(thread) == "thread" and coroutine.status(thread) ~= "dead" then
            Runtime.jobs[thread] = true
        end
        return thread
    end
    Runtime.task = setmetatable({
        spawn = function(fn, ...) return launch("spawn", nil, fn, ...) end,
        defer = function(fn, ...) return launch("defer", nil, fn, ...) end,
        delay = function(seconds, fn, ...) return launch("delay", seconds, fn, ...) end,
    }, {__index = nativeTask})
end


PlayerGui = LocalPlayer:WaitForChild("PlayerGui", 15)
if not Runtime.alive() then return end
GuiParent = GuiParent or PlayerGui
if not GuiParent then warn("AM: PlayerGui unavailable") Runtime.stop("PlayerGui unavailable") return end

local OLD_GUI_NAMES = {
    GUI_NAME,
    BOOT_NAME,

    "AdoptMeTradeAnalyzerV11",
    "AdoptMeTradeAnalyzerV111",
    "AdoptMeTradeAnalyzerV112",
    "AdoptMeTradeAnalyzerV113",
    "AdoptMeTradeAnalyzerV114",
    "AdoptMeTradeAnalyzerV115",
    "AdoptMeTradeAnalyzerV1151",
    "AdoptMeTradeAnalyzerV1152",
    "AdoptMeTradeAnalyzerV1153",
    "AdoptMeTradeAnalyzerV1160",
    "AdoptMeTradeAnalyzerV1161",
    "AdoptMeTradeAnalyzerV1162",
    "AdoptMeTradeAnalyzerV1170",
    "AdoptMeTradeAnalyzerV1171",
    "AdoptMeTradeAnalyzerV1172",
    "AdoptMeTradeAnalyzerV1173",
    "AdoptMeTradeAnalyzerV1175",
    "AdoptMeTradeAnalyzerV1176",
    "AdoptMeTradeAnalyzerV1177",
    "AdoptMeTradeAnalyzerV1178",
    "AdoptMeTradeAnalyzerV1179",
    "AdoptMeTradeAnalyzerV11710",
    "AdoptMeTradeAnalyzerV11711",
    "AdoptMeTradeAnalyzerV11712",
    "AdoptMeTradeAnalyzerV11713",
    "AdoptMeTradeAnalyzerV11714",
    "AdoptMeTradeAnalyzerV11715",
    "AdoptMeTradeAnalyzerV11716",
    "AdoptMeTradeAnalyzerV11717",
    "AdoptMeTradeAnalyzerV11718",
    "AdoptMeTradeAnalyzerV11719",

    "AM_ANALYZER_BOOT_V1153",
    "AM_ANALYZER_BOOT_V1160",
    "AM_ANALYZER_BOOT_V1161",
    "AM_ANALYZER_BOOT_V1162",
    "AM_ANALYZER_BOOT_V1170",
    "AM_ANALYZER_BOOT_V1171",
    "AM_ANALYZER_BOOT_V1172",
    "AM_ANALYZER_BOOT_V1173",
    "AM_ANALYZER_BOOT_V1175",
    "AM_ANALYZER_BOOT_V1176",
    "AM_ANALYZER_BOOT_V1177",
    "AM_ANALYZER_BOOT_V1178",
    "AM_ANALYZER_BOOT_V1179",
    "AM_ANALYZER_BOOT_V11710",
    "AM_ANALYZER_BOOT_V11711",
    "AM_ANALYZER_BOOT_V11712",
    "AM_ANALYZER_BOOT_V11713",
    "AM_ANALYZER_BOOT_V11714",
    "AM_ANALYZER_BOOT_V11715",
    "AM_ANALYZER_BOOT_V11716",
    "AM_ANALYZER_BOOT_V11717",
    "AM_ANALYZER_BOOT_V11718",
    "AM_ANALYZER_BOOT_V11719",
}


for _, parent in ipairs({GuiParent, PlayerGui}) do
    for _, object in ipairs(parent:GetChildren()) do
        if table.find(OLD_GUI_NAMES, object.Name) then object:Destroy() end
    end
end


--============================================================
-- COLORS
--============================================================

local C = {
    BG=Color3.fromRGB(12,17,27), TOP=Color3.fromRGB(17,24,38),
    SIDE=Color3.fromRGB(15,22,35), PANEL=Color3.fromRGB(22,31,47),
    PANEL2=Color3.fromRGB(32,44,64), SLOT=Color3.fromRGB(42,56,78),
    TEXT=Color3.fromRGB(241,246,255), MUTED=Color3.fromRGB(166,183,207),
    ACCENT=Color3.fromRGB(100,226,203), GREEN=Color3.fromRGB(102,236,175),
    RED=Color3.fromRGB(255,126,144), YELLOW=Color3.fromRGB(255,205,107),
    PURPLE=Color3.fromRGB(183,164,255), ORANGE=Color3.fromRGB(255,164,104),
    EDGE=Color3.fromRGB(72,92,117), SELECT=Color3.fromRGB(25,64,69),
}
Runtime.ui = {motion=true}
local function corner(obj,r)
    local c=Instance.new("UICorner")
    c.CornerRadius=UDim.new(0,r or 10)
    c.Parent=obj
    return c
end
local function stroke(obj,alpha)
    local s=Instance.new("UIStroke")
    s.ApplyStrokeMode=Enum.ApplyStrokeMode.Border
    s.Color=C.EDGE
    s.Transparency=alpha or .48
    s.Parent=obj
    return s
end
do
    local ui=Runtime.ui
    local service=game:GetService("TweenService")
    function ui.ease(o,goal,seconds)
        -- TweenService supersedes the previous tween for each changed property.
        if ui.motion then
            local tween=service:Create(o,TweenInfo.new(seconds or .17,Enum.EasingStyle.Quart,Enum.EasingDirection.Out),goal)
            tween:Play()
        else
            for key,v in pairs(goal) do o[key]=v end
        end
    end
    function ui.frame(parent,size,pos,color,r)
        local f=Instance.new("Frame")
        f.Size,f.Position,f.BackgroundColor3=size,pos,color
        f.BorderSizePixel=0
        if r then corner(f,r) end
        f.Parent=parent
        return f
    end
    function ui.wash(obj,a,b)
        local grad=Instance.new("UIGradient")
        grad.Color=ColorSequence.new(a,b)
        grad.Rotation=20
        grad.Parent=obj
        obj.BackgroundColor3=Color3.new(1,1,1)
    end
    function ui.feedback(b)
        b.AutoButtonColor=false
        local edge=stroke(b,.78)
        local hovered=false
        local function light(down)
            if not b.Active then return end
            ui.ease(edge,{Transparency=down and .02 or hovered and .27 or .78,
                Color=(down or hovered) and C.ACCENT or C.EDGE,Thickness=down and 2 or 1},.12)
        end
        Runtime.connect(b.MouseEnter,function() hovered=true light(false) end)
        Runtime.connect(b.MouseLeave,function() hovered=false light(false) end)
        Runtime.connect(b.InputBegan,function(i)
            if i.UserInputType==Enum.UserInputType.Touch or i.UserInputType==Enum.UserInputType.MouseButton1 then light(true) end
        end)
        Runtime.connect(b.InputEnded,function(i)
            if i.UserInputType==Enum.UserInputType.Touch then hovered=false end
            light(false)
        end)
    end
end

local function label(
    parent,
    text,
    size,
    position,
    font,
    textSize,
    color,
    alignment
)

    local value =
        Instance.new(
            "TextLabel"
        )

    value.BackgroundTransparency =
        1

    value.Size =
        size

    value.Position =
        position

    value.Text =
        text or ""

    value.Font =
        font
        or Enum.Font.Gotham

    value.TextSize =
        textSize
        or 14

    value.TextColor3 =
        color
        or C.TEXT

    value.TextXAlignment =
        alignment
        or Enum.TextXAlignment.Left

    value.TextYAlignment =
        Enum.TextYAlignment.Center

    value.Parent =
        parent

    return value
end


local function button(
    parent,
    text,
    size,
    position
)

    local value =
        Instance.new(
            "TextButton"
        )

    value.Size =
        size

    value.Position =
        position

    value.BackgroundColor3 =
        C.PANEL2

    value.BorderSizePixel =
        0

    value.Text =
        text or ""

    value.TextColor3 =
        C.TEXT

    value.Font =
        Enum.Font.GothamBold

    value.TextSize=12
    value.TextWrapped=true
    value.Parent =
        parent

    corner(
        value,
        7
    )
    Runtime.ui.feedback(value)
    return value
end


local function textBox(
    parent,
    text,
    placeholder,
    size,
    position
)

    local value =
        Instance.new(
            "TextBox"
        )

    value.Size =
        size

    value.Position =
        position

    value.BackgroundColor3 =
        C.PANEL2

    value.BorderSizePixel =
        0

    value.Text =
        tostring(
            text or ""
        )

    value.PlaceholderText =
        placeholder
        or ""

    value.PlaceholderColor3 =
        C.MUTED

    value.TextColor3 =
        C.TEXT

    value.Font =
        Enum.Font.Code

    value.TextSize =
        13

    value.ClearTextOnFocus =
        false

    value.Parent =
        parent

    corner(
        value,
        7
    )
    local edge=stroke(value,.63)
    Runtime.connect(value.Focused,function()
        Runtime.ui.ease(edge,{Transparency=.05,Color=C.ACCENT})
    end)
    Runtime.connect(value.FocusLost,function()
        Runtime.ui.ease(edge,{Transparency=.63,Color=C.EDGE})
    end)
    return value
end


local function makeScroll(
    parent,
    size,
    position
)

    local value =
        Instance.new(
            "ScrollingFrame"
        )

    value.Size =
        size

    value.Position =
        position

    value.BackgroundColor3 =
        C.PANEL

    value.BorderSizePixel =
        0

    value.CanvasSize =
        UDim2.fromOffset(
            0,
            0
        )

    value.AutomaticCanvasSize =
        Enum.AutomaticSize.Y

    value.ScrollBarThickness =
        4
    value.ScrollBarImageColor3=C.ACCENT
    value.ScrollBarImageTransparency=.24

    value.Parent =
        parent

    corner(
        value,
        8
    )

    return value
end

do
    local ui=Runtime.ui
    function ui.fitStatus(t)
        t.TextScaled=true
        local cap=Instance.new("UITextSizeConstraint")
        cap.MaxTextSize=12
        cap.Parent=t
    end
    function ui.title(page,title)
        local t=label(page,title,UDim2.new(1,-32,0,40),UDim2.fromOffset(16,3),Enum.Font.GothamBold,19,C.TEXT)
        t.TextTruncate=Enum.TextTruncate.AtEnd
        return t
    end
    function ui.readout(page,y,foot)
        local scroll=makeScroll(page,UDim2.new(1,-28,1,-y-foot),UDim2.fromOffset(14,y))
        scroll.ScrollingDirection=Enum.ScrollingDirection.Y
        stroke(scroll,.7)
        local box=textBox(scroll,"","",UDim2.new(1,-32,0,22),UDim2.fromOffset(13,10))
        box.BackgroundTransparency=1
        box.MultiLine,box.TextEditable,box.TextWrapped=true,false,true
        box.TextXAlignment,box.TextYAlignment=Enum.TextXAlignment.Left,Enum.TextYAlignment.Top
        box.TextSize,box.LineHeight=13,1.18
        box.AutomaticSize=Enum.AutomaticSize.Y
        box.TextColor3=Color3.fromRGB(212,224,242)
        box:FindFirstChildOfClass("UIStroke").Enabled=false
        local padding=Instance.new("UIPadding")
        padding.PaddingBottom=UDim.new(0,12)
        padding.Parent=scroll
        return box
    end
end

local function addListLayout(
    parent,
    padding
)

    local layout =
        Instance.new(
            "UIListLayout"
        )

    layout.Padding =
        UDim.new(
            0,
            padding or 5
        )

    layout.SortOrder =
        Enum.SortOrder.LayoutOrder

    layout.Parent =
        parent


    local pad =
        Instance.new(
            "UIPadding"
        )

    pad.PaddingTop =
        UDim.new(
            0,
            7
        )

    pad.PaddingBottom =
        UDim.new(
            0,
            7
        )

    pad.PaddingLeft =
        UDim.new(
            0,
            7
        )

    pad.PaddingRight =
        UDim.new(
            0,
            7
        )

    pad.Parent =
        parent

    return layout
end


--============================================================
-- BASIC HELPERS
--============================================================

local function num(value)
    local result = type(value) == "number" and value or tonumber(value)
    if result == nil or result ~= result or math.abs(result) == math.huge then return nil end
    return result
end

function Runtime.priceFieldsValid(entry)
    if type(entry) ~= "table" then return false end
    local any = false
    for _, field in ipairs({"value","regularValue","neonValue","megaValue","npRegularValue","npNeonValue","npMegaValue","fValue","rValue","frValue","nfValue","nrValue","mfValue","mrValue"}) do
        if entry[field] ~= nil then
            local price = num(entry[field])
            if price == nil or price < 0 then return false end
            any = true
        end
    end
    return any
end

Runtime.catalogFields = {
    "category", "value", "regularValue", "neonValue", "megaValue", "npRegularValue", "npNeonValue", "npMegaValue",
    "fValue", "rValue", "frValue", "nfValue", "nrValue", "mfValue", "mrValue",
    "demand", "regularDemand", "neonDemand", "megaDemand", "npRegularDemand", "npNeonDemand", "npMegaDemand",
    "fDemand", "rDemand", "frDemand", "nfDemand", "nrDemand", "mfDemand", "mrDemand",
    "rarity", "pet_rarity", "petRarity", "rarity_name", "rarityName",
}
function Runtime.normalizeCatalogDemand(raw)
    if type(raw)=="number" then
        if raw==1 or raw==2 or raw==3 then return raw end
    elseif type(raw)=="string" then
        local label=raw:match("^%s*(.-)%s*$"):lower()
        if label=="1" or label=="2" or label=="3" then return tonumber(label) end
        return ({low=1,medium=2,decent=2,high=3})[label]
    end
    return nil
end
function Runtime.catalogRarity(raw)
    if type(raw)=="table" then raw=raw.name or raw.Name or raw.value or raw.Value end
    if type(raw)~="string" then return nil end
    local key=raw:lower():gsub("’", "'"):gsub("&", "and"):gsub("[^%w]","")
    if ({common=true,uncommon=true,rare=true,ultrarare=true,legendary=true})[key] then return key end
    return nil
end
function Runtime.catalogFieldValue(field,value)
    if value==nil then return "missing" end
    if field=="category" or field:lower():find("value",1,true) then
        local parsed=num(value)
        return parsed and string.format("%.17g",parsed) or "invalid:" .. tostring(value)
    end
    if field:lower():find("demand",1,true) then
        local stars=Runtime.normalizeCatalogDemand(value)
        if stars then return "stars:" .. stars end
    elseif field:lower():find("rarity",1,true) then
        local rarity=Runtime.catalogRarity(value)
        if rarity then return "rarity:" .. rarity end
    end
    return type(value) .. ":" .. tostring(value):lower()
end
function Runtime.catalogFieldsConflict(a,b)
    local rarityA,rarityB
    for _,field in ipairs(Runtime.catalogFields) do
        if a[field]~=nil and b[field]~=nil
            and Runtime.catalogFieldValue(field,a[field])~=Runtime.catalogFieldValue(field,b[field]) then return true end
        if field:lower():find("rarity",1,true) then
            local ar,br=Runtime.catalogRarity(a[field]),Runtime.catalogRarity(b[field])
            if ar then
                if rarityA and rarityA~=ar then return true end
                rarityA=ar
            end
            if br then
                if rarityB and rarityB~=br then return true end
                rarityB=br
            end
        end
    end
    return rarityA~=nil and rarityB~=nil and rarityA~=rarityB
end
-- A conflict carries evidence, but never a usable price. Evidence is sorted
-- so response order cannot select a price or change its quarantine identity.
function Runtime.catalogQuarantineValid(entry)
    if type(entry)~="table" or entry.__ambiguous~=true or type(entry.name)~="string"
        or type(entry.__conflicts)~="table" then return false end
    local count=0
    for token,present in pairs(entry.__conflicts) do
        if type(token)~="string" or token=="" or present~=true then return false end
        count+=1
    end
    return count>=2
end

function Runtime.quarantineCatalogEntry(previous, object)
    local result
    if Runtime.catalogQuarantineValid(previous) then
        result=previous
    else
        result={name=previous.name,id=previous.id,__ambiguous=true,__conflicts={}}
        local token=string.format("%q:%s",tostring(previous.id),Runtime.catalogEntryFingerprint(previous))
        result.__conflicts[token]=true
    end
    local token=string.format("%q:%s",tostring(object.id),Runtime.catalogEntryFingerprint(object))
    result.__conflicts[token]=true
    if result.id==nil or object.id==nil or tostring(result.id)~=tostring(object.id) then result.id=nil end
    return result
end

function Runtime.catalogEntryFingerprint(entry)
    if Runtime.catalogQuarantineValid(entry) then
        local tokens={}
        for token in pairs(entry.__conflicts) do tokens[#tokens+1]=string.format("%q",token) end
        table.sort(tokens)
        return "AMBIGUOUS:"..table.concat(tokens,"|")
    end
    local values={string.format("%q",tostring(entry.name))}
    for _,field in ipairs(Runtime.catalogFields) do
        values[#values+1]=string.format("%q",Runtime.catalogFieldValue(field,entry[field]))
    end
    return table.concat(values,":")
end

local function round(value, decimals)
    value = num(value)
    if value == nil then return nil end
    decimals = math.clamp(math.floor(tonumber(decimals) or 6), 0, 12)
    if value == 0 then return 0 end
    -- AMVGG passes a JS Number to big.js; decimal rounding must use the
    -- shortest representation that round-trips to that same double.
    local absolute = math.abs(value)
    local text = string.format("%.17g", absolute)
    for precision = 1, 16 do
        local candidate = string.format("%." .. precision .. "g", absolute)
        if tonumber(candidate) == absolute then text = candidate break end
    end
    local mantissa, exponent = text:match("^([^eE]+)[eE]([+-]?%d+)$")
    mantissa, exponent = mantissa or text, tonumber(exponent) or 0
    local point = mantissa:find(".", 1, true)
    local digits = mantissa:gsub("%.", "")
    local keep = (point and point - 1 or #mantissa) + exponent + decimals
    local retained, nextDigit
    if keep < 0 then return 0 end
    if keep == 0 then
        retained, nextDigit = "0", tonumber(digits:sub(1, 1)) or 0
    elseif keep >= #digits then
        return value
    else
        retained, nextDigit = digits:sub(1, keep), tonumber(digits:sub(keep + 1, keep + 1)) or 0
    end
    local rounded = tonumber(retained) or 0
    if nextDigit >= 5 then rounded += 1 end
    return (value < 0 and -rounded or rounded) / (10 ^ decimals)
end


local function valueText(value)

    if type(value) ~= "number" then
        return "?"
    end

    if
        math.abs(value)
        < 0.000000001
    then

        return "0"
    end

    local text

    if
        math.abs(value)
        >= 100
    then

        text =
            string.format(
                "%.2f",
                value
            )

    elseif
        math.abs(value)
        >= 1
    then

        text =
            string.format(
                "%.4f",
                value
            )

    else

        text =
            string.format(
                "%.6f",
                value
            )
    end

    text =
        text:gsub(
            "0+$",
            ""
        )

    text =
        text:gsub(
            "%.$",
            ""
        )

    return text
end


local function normalize(text)

    text =
        tostring(
            text
            or ""
        )

    text =
        text:lower()

    text =
        text:gsub(
            "’",
            "'"
        )

    text =
        text:gsub(
            "&",
            "and"
        )

    text =
        text:gsub(
            "[^%w]",
            ""
        )

    return text
end


local function aliases(text)

    local result =
        {}

    local function add(value)

        local key =
            normalize(
                value
            )

        if key ~= "" then
            result[key] = true
        end
    end

    local original = tostring(text or ""):lower()

    add(
        original
    )

    -- Parenthetical qualifiers are meaningful item identity, never a generic alias.

    add(
        original:gsub(
            "chocobunny",
            "choccybunny"
        )
    )

    add(
        original:gsub(
            "choccybunny",
            "chocobunny"
        )
    )

    add(
        original:gsub(
            "%-",
            " "
        )
    )

    return result
end


local function shallowCopy(source)

    local result =
        {}

    if type(source) ~= "table" then
        return result
    end

    for key,
        value in pairs(
            source
        )
    do

        result[key] =
            value
    end

    return result
end


--============================================================
-- BOOT GUI
--============================================================

local BootGui =
    Instance.new(
        "ScreenGui"
    )

BootGui.Name =
    BOOT_NAME

BootGui.ResetOnSpawn =
    false

BootGui.DisplayOrder =
    1000000

BootGui.Parent =
    GuiParent
Runtime.boot = BootGui


local BootFrame =
    Instance.new(
        "Frame"
    )

BootFrame.Size=UDim2.new(.91,0,0,94)
BootFrame.AnchorPoint=Vector2.new(.5,0)
BootFrame.Position=UDim2.new(.5,0,.14,0)
do
    local max=Instance.new("UISizeConstraint")
    max.MaxSize=Vector2.new(514,94)
    max.Parent=BootFrame
    local track=Runtime.ui.frame(BootFrame,UDim2.new(1,-28,0,4),UDim2.fromOffset(14,78),C.SLOT,2)
    Runtime.ui.progress=Runtime.ui.frame(track,UDim2.fromScale(0,1),UDim2.fromOffset(0,0),C.ACCENT,2)
end
BootFrame.BackgroundColor3 =
    C.TOP

BootFrame.BorderSizePixel =
    0

BootFrame.Parent =
    BootGui


corner(
    BootFrame,
    10
)


stroke(
    BootFrame,
    0.2
)


local BootText =
    label(
        BootFrame,
        "",
        UDim2.new(
            1,
            -20,
            1,
            -12
        ),
        UDim2.fromOffset(
            10,
            6
        ),
        Enum.Font.Code,
        13,
        C.TEXT
    )

BootText.TextWrapped =
    true


local function setBoot(
    step,
    text,
    errorState
)

    local stepIndex=tonumber(tostring(step):match("^(%d+)/9"))
    if stepIndex and Runtime.ui.progress.Parent then
        Runtime.ui.ease(Runtime.ui.progress,{Size=UDim2.fromScale(math.clamp(stepIndex/9,0,1),1)},.22)
    end
    BootText.Text =
        "ADOPT ME ANALYZER V"
        .. VERSION
        .. "\n"
        .. tostring(step)
        .. "  "
        .. tostring(text)

    BootText.TextColor3 =
        errorState
        and C.RED
        or C.TEXT

    print(
        "[AM V"
        .. VERSION
        .. "]",
        step,
        text
    )
end


local function traceback(errorMessage)

    local result =
        tostring(
            errorMessage
        )

    if
        debug
        and type(
            debug.traceback
        ) == "function"
    then

        local ok,
            trace =
            pcall(
                debug.traceback
            )

        if ok then

            result =
                result
                .. "\n"
                .. tostring(
                    trace
                )
        end
    end

    return result
end


--============================================================
-- ADOPT ME MODULES
--============================================================

setBoot(
    "1/9",
    "LOADING ADOPT ME"
)


local Fsys
local ClientData
local ItemDB
local RouterClient

function Runtime.bootCall(fn, seconds, label)
    local stuck=Runtime.bootStuckThread
    if type(stuck)=="thread" and coroutine.status(stuck)~="dead" then return false,"MODULE WORKER BUSY" end
    Runtime.bootStuckThread=nil
    local operation = {done=false}
    local thread = Runtime.task.spawn(function()
        local result = table.pack(pcall(fn))
        if not operation.abandoned then operation.result, operation.done = result, true end
    end)
    local started = os.clock()
    local deadline, nextProgress = started + seconds, started + 5
    while Runtime.alive() and not operation.done and os.clock() < deadline do
        if label and os.clock() >= nextProgress then
            setBoot("1/9", "WAITING FOR " .. label .. " • " .. math.floor(os.clock()-started) .. "s")
            nextProgress = os.clock() + 5
        end
        Runtime.task.wait(.05)
    end
    if not Runtime.alive() or not operation.done then
        operation.abandoned = true
        if type(thread)=="thread" then
            pcall(Runtime.task.cancel,thread)
            if coroutine.status(thread)=="dead" then Runtime.jobs[thread]=nil
            else Runtime.bootStuckThread=thread end
        end
        return false, Runtime.alive() and "MODULE LOAD TIMEOUT" or "MODULE LOAD CANCELLED"
    end
    return table.unpack(operation.result, 1, operation.result.n)
end

function Runtime.loadBootModule(label, fn, seconds)
    local deadline = os.clock() + (seconds or 60)
    local failure = "MODULE UNAVAILABLE"
    for attempt=1,3 do
        if not Runtime.alive() then error(label .. ": MODULE LOAD CANCELLED") end
        local remaining = deadline-os.clock()
        if remaining <= 0 then break end
        local ok, value = Runtime.bootCall(fn, remaining, label)
        if ok and type(value) == "table" then return value end
        failure = ok and "INVALID MODULE RESULT" or tostring(value)
        if failure == "MODULE LOAD TIMEOUT" or failure == "MODULE LOAD CANCELLED" or failure == "MODULE WORKER BUSY" then break end
        if attempt < 3 and os.clock() < deadline then
            setBoot("1/9", "RETRY " .. label .. " • " .. attempt .. "/3")
            Runtime.task.wait(math.min(1,math.max(0,deadline-os.clock())))
        end
    end
    error(label .. ": " .. failure)
end


do

    local ok, err
    for attempt=1,3 do
        if not Runtime.alive() then return false, "BOOT CANCELLED" end
        ok, err = xpcall(
            function()

                local module = RS:WaitForChild("Fsys", 60)
                assert(module, "Fsys module unavailable")
                Fsys = Runtime.loadBootModule("Fsys require", function() return require(module) end, 60)

                if not Runtime.alive() then return end

                assert(
                    type(Fsys)
                    == "table",
                    "Fsys invalid"
                )

                assert(
                    type(Fsys.load)
                    == "function",
                    "Fsys.load missing"
                )

                ClientData = Runtime.loadBootModule("ClientData", function() return Fsys.load("ClientData") end, 60)

                if not Runtime.alive() then return end

                ItemDB = Runtime.loadBootModule("ItemDB", function() return Fsys.load("ItemDB") end, 60)

                if not Runtime.alive() then return end

                pcall(
                    function()

                        RouterClient = Runtime.loadBootModule("RouterClient", function() return Fsys.load("RouterClient") end, 20)
                    end
                )

                if not Runtime.alive() then return end

                assert(
                    type(ClientData)
                    == "table",
                    "ClientData invalid"
                )

                assert(
                    type(ItemDB)
                    == "table",
                    "ItemDB invalid"
                )
            end,

            traceback
        )

        if not Runtime.alive() then return false, "BOOT CANCELLED" end
        if ok then break end
        if attempt < 3 then
            setBoot("1/9", "MODULE BOOT RETRY " .. (attempt+1) .. "/3 • " .. tostring(err):sub(1,160))
            local untilAt=os.clock()+attempt*3
            while Runtime.alive() and os.clock()<untilAt do Runtime.task.wait(.1) end
        end
    end
    if not ok then

        setBoot(
            "ERROR",
            err,
            true
        )

        Runtime.bootStatus = "FAILED"
        Runtime.initializingThread = nil
        local bootKey=tostring(game.JobId)..":"..tostring(game.PlaceId)
        if ENV.__AM_ANALYZER_TELEPORT_BOOT==bootKey then ENV.__AM_ANALYZER_TELEPORT_BOOT=nil end
        return false, err
    end
end


setBoot(
    "2/9",
    "CLIENT DATA OK"
)


--============================================================
-- ITEM DB
--============================================================

local CATEGORY_DISPLAY = {

    pets =
        "PET",

    pet_accessories =
        "PET WEAR",

    strollers =
        "STROLLER",

    food =
        "FOOD",

    vehicles =
        "VEHICLE",

    toys =
        "TOY",

    gifts =
        "GIFT",

    stickers =
        "STICKER",

    houses =
        "HOUSE",
}


local ADOPT_TO_AMVGG = {
    transport = "vehicles",

    pet_accessories =
        "petwear",

    strollers =
        "strollers",

    food =
        "food",

    vehicles =
        "vehicles",

    toys =
        "toys",

    gifts =
        "gifts",

    stickers =
        "stickers",

    houses =
        "houses",
}


-- Enrich incomplete trade records without changing the original ClientData.
-- A verified game ID or one unambiguous ItemDB category is required.
function Runtime.resolveItem(item)
    if type(item) ~= "table" then return item end
    if type(item.category) == "string" and item.category ~= "" then return item end
    local result = table.clone(item)
    if item.category ~= nil and item.category ~= "" then
        result.__amIdentityReason = "INVALID CATEGORY"
        return result
    end
    local kind = item.kind
    if type(kind) ~= "string" or kind == "" then
        result.__amIdentityReason = "ITEM ID MISSING"
        return result
    end
    if kind == "pet_riding_potion" or kind == "pet_flying_potion" then
        result.category = "food"
        return result
    end
    local found
    for category, bucket in pairs(ItemDB) do
        if type(category) == "string" and type(bucket) == "table" and bucket[kind] ~= nil then
            if found and found ~= category then
                result.__amIdentityReason = "CATEGORY AMBIGUOUS"
                return result
            end
            found = category
        end
    end
    result.category = found
    result.__amIdentityReason = found == nil and "CATEGORY MISSING" or nil
    return result
end

local function getItemDB(item)

    if type(item) ~= "table" then
        return nil
    end

    item = Runtime.resolveItem(item)
    local category =
        ItemDB[
            item.category
        ]

    if type(category) ~= "table" then
        return nil
    end

    return
        category[
            item.kind
        ]
end


local function getItemName(item)

    if type(item) ~= "table" then
        return "Unknown Item"
    end

    local db =
        getItemDB(
            item
        )

    if type(db) == "table" then

        if db.name then

            return
                tostring(
                    db.name
                )
        end

        if db.display_name then

            return
                tostring(
                    db.display_name
                )
        end
    end

    return
        tostring(
            item.kind
            or item.name
            or "Unknown Item"
        )
end


-- Verified Adopt Me food identities. Their in-game display names include
-- (Forever), while AMVGG uses these canonical names. Never strip arbitrary
-- parenthetical qualifiers from other pets/items or guess a potion price.
function Runtime.catalogNameAlias(item)
    if type(item) ~= "table" or item.category ~= "food" then return nil end
    if item.kind == "pet_riding_potion" then return "Ride-A-Pet Potion" end
    if item.kind == "pet_flying_potion" then return "Fly-A-Pet Potion" end
    return nil
end

local function getCategoryDisplay(item)

    local category =
        tostring(
            item
            and item.category
            or "unknown"
        )

    return
        CATEGORY_DISPLAY[
            category
        ]
        or category:upper()
end


--============================================================
-- PET VARIANT
--============================================================

local function getVariant(item)
    if type(item) ~= "table" or item.category ~= "pets" then
        return ""
    end

    -- A missing properties record is not proof of the NP variant. Eggs
    -- have no pet variants and are exempt only after catalog identification.
    local p = item.properties
    if type(p) ~= "table" then
        if Runtime.variantlessItem and Runtime.variantlessItem(item) then return "NP" end
        return "UNKNOWN", "PET PROPERTIES MISSING/INVALID"
    end
    for _, field in ipairs({"flyable", "rideable", "neon", "mega_neon"}) do
        if p[field] ~= nil and type(p[field]) ~= "boolean" then
            return "UNKNOWN", "INVALID PET PROPERTY " .. field
        end
    end
    -- Adopt Me's populated properties tables use sparse boolean flags:
    -- absent flags mean false; absence of the whole table means unknown.
    local F = p.flyable == true
    local R = p.rideable == true
    local N = p.neon == true
    local M = p.mega_neon == true

    if M then
        if F and R then
            return "MFR"
        end

        if F then
            return "MF"
        end

        if R then
            return "MR"
        end

        return "M"
    end

    if N then
        if F and R then
            return "NFR"
        end

        if F then
            return "NF"
        end

        if R then
            return "NR"
        end

        return "N"
    end

    if F and R then
        return "FR"
    end

    if F then
        return "F"
    end

    if R then
        return "R"
    end

    return "NP"
end


--============================================================
-- PET TRADE FILTER
--============================================================
-- Incoming-side rules use only the owner's exact name lists.
-- Listed pets need Fly OR Ride in every regular/Neon/Mega variant.
-- Unlisted pets are counted normally, regardless of rarity or evolution.
-- An excluded incoming item has zero value/credit; other items still count.
-- These incoming lists never filter our inventory or our offered items.

local CommonPetFilter = {}

do
    local commonNames = {
        ["buffalo"] = true,
        ["cat"] = true,
        ["dog"] = true,
        ["otter"] = true,
        ["chicken"] = true,
        ["robin"] = true,
        ["bandicoot"] = true,
        ["chick"] = true,
        ["tasmanian tiger"] = true,
        ["ground sloth"] = true,
        ["stingray"] = true,
        ["wolpertinger"] = true,
        ["walrus"] = true,
        ["bullfrog"] = true,
        ["ant"] = true,
        ["mouse"] = true,
        ["dugong"] = true,
        ["sado mole"] = true,
        ["bali starling"] = true,
        ["malayan tapir"] = true,
        ["malaysian tapir"] = true,
        ["maleo bird"] = true,
        ["liger"] = true,
        ["mosquito"] = true,
        ["piranha"] = true,
        ["flying fish"] = true,
        ["bluebottle fly"] = true,
        ["mongoose"] = true,
        ["cockroach"] = true,
        ["beluga whale"] = true,
        ["beluga"] = true,
        ["armadillo"] = true,
        ["coyote"] = true,
        ["sandfish"] = true,
        ["brachiosaurus"] = true,
        ["garden snake"] = true,
        ["classic teapot"] = true,
        ["kid goat"] = true,
        ["show pony"] = true,
        ["urchin"] = true,
        ["frankenfeline"] = true,
        ["ratatoskr"] = true,
        ["hopbop"] = true,
        ["bakeneko"] = true,
        ["burtaur"] = true,
        ["blue butterfly"] = true,
        ["island tarsier"] = true,
        ["tegu"] = true,
        ["aye aye"] = true,
        ["japanese snow fairy"] = true,
        ["california condor"] = true,
        ["galapagos sea lion"] = true,
        ["jiggly jerboa"] = true,
        ["rubber ducky"] = true,
        ["dirty ducky"] = true,
        ["red panda ducky"] = true,
        ["gecko ducky"] = true,
        ["sheepdog ducky"] = true,
        ["ghost"] = true,
        ["angelfish"] = true,
        ["ash zebra"] = true,
        ["forest sprite"] = true,
        ["ms. muffet"] = true,
        ["ms muffet"] = true,
        ["pinkypillar"] = true,
    }

    -- Existing own-side minimum exemptions. Keep separate from the
    -- explicit incoming list so changing that list never affects our side.
    local customUnwantedNames = {
        ["cat"] = true,
        ["tegu"] = true,
        ["buffalo"] = true,
        ["beaver"] = true,
        ["bunny"] = true,
        ["dog"] = true,
        ["snow cat"] = true,
        ["zebra"] = true,
        ["tree frog"] = true,
        ["donkey"] = true,
        ["fennec fox"] = true,
        ["fennex fox"] = true,
        ["chocolate labrador"] = true,
        ["orangutan"] = true,
        ["rabbit"] = true,
        ["puma"] = true,
        ["mouse"] = true,
        ["otter"] = true,
        ["snow puma"] = true,
        ["camel"] = true,
        ["ant"] = true,
        ["crimson cape"] = true,
        ["granny wolf"] = true,
        ["clumpty"] = true,
    }

    -- Owner-confirmed incoming pet list, checked against AMVGG on 2026-10-13.
    -- Exact normalized names only: Cat never matches Kitty Bat, and
    -- Cocoadile never matches Crocodile.
    local minimumPotionIncomingNames = {
        ["Cat"] = true,
        ["Buffalo"] = true,
        ["Dog"] = true,
        ["Snow Cat"] = true,
        ["Fennec Fox"] = true,
        ["Rabbit"] = true,
        ["Puma"] = true,
        ["Poodle"] = true,
        ["Mahi Mahi"] = true,
        ["Mouse"] = true,
        ["Otter"] = true,
        ["Snow Puma"] = true,
        ["Camel"] = true,
        ["Parakeet"] = true,
        ["Ant"] = true,
        ["Granny Wolf"] = true,
        ["Clumpty"] = true,
        ["Princess Mare"] = true,
        ["Budgie Witch"] = true,
        ["Pinkypillar"] = true,
        ["Ms. Muffet"] = true,
        ["2026 Birthday Butterfly"] = true,
        ["Violet Friend"] = true,
        ["Sunflower Friend"] = true,
        ["Chestnut Glyptodon"] = true,
        ["Ruddy Duck"] = true,
        ["Forest Sprite"] = true,
        ["Oakee Knight"] = true,
        ["Oakee"] = true,
        ["Stygian Owl"] = true,
        ["Irish Setter"] = true,
        ["River Otter"] = true,
        ["Rainbow Trout"] = true,
        ["Clubtail Dragonfly"] = true,
        ["Sheepdog Ducky"] = true,
        ["Pilot Gull"] = true,
        ["Gecko Ducky"] = true,
        ["Nurse Shark"] = true,
        ["Red Panda Ducky"] = true,
        ["Bison"] = true,
        ["Unicorn Ducky"] = true,
        ["Glyptodon Ducky"] = true,
        ["Rubber Ducky"] = true,
        ["White Choccybunny"] = true,
        ["Milk Choccybunny"] = true,
        ["Jiggly Jerboa"] = true,
        ["Gummy Guana"] = true,
        ["Black Tiger"] = true,
        ["Mexican Wolf"] = true,
        ["Black Rhino"] = true,
        ["Kakapo"] = true,
        ["Galapagos Sea Lion"] = true,
        ["California Condor"] = true,
        ["Fire Foal"] = true,
        ["Magpie"] = true,
        ["Sneak Weasel"] = true,
        ["Japanese Snow Fairy"] = true,
        ["Angus Cow"] = true,
        ["Humbug"] = true,
        ["Shih Tzu"] = true,
        ["Aye Aye"] = true,
        ["Tegu"] = true,
        ["Abyssinian Cat"] = true,
        ["Ocelot"] = true,
        ["Beaver"] = true,
        ["Bunny"] = true,
        ["Gold Mahi Mahi"] = true,
        ["Zebra"] = true,
        ["Tree Frog"] = true,
        ["Donkey"] = true,
        ["Muskrat"] = true,
        ["Chocolate Labrador"] = true,
        ["Orangutan"] = true,
        ["Ribbon Seal"] = true,
        ["Grinmoire"] = true,
        ["Bolt"] = true,
        ["Jacobin Pigeon"] = true,
        ["Blue Cat"] = true,
        ["Pink Dog"] = true,
        ["Little Lamb"] = true,
        ["Crimson Cape"] = true,
        ["Gumball Caterpillar"] = true,
        ["Pangolin"] = true,
        ["Tree Sasquatch"] = true,
        ["Patchy Bear"] = true,
        ["Water Opossum"] = true,
        ["Red Panda"] = true,
        ["Robot"] = true,
        ["Blue Butterfly"] = true,
        ["Shiba Inu"] = true,
        ["Flying Fish"] = true,
        ["Corgi"] = true,
        ["Chanekeh"] = true,
        ["Swordfish"] = true,
        ["Badger"] = true,
        ["Caramelgeist"] = true,
        ["Mummy Spider"] = true,
        ["Jumpscare"] = true,
        ["Samoyed"] = true,
        ["Angus Calf"] = true,
        ["Turtle Doves"] = true,
        ["Jumping Spider"] = true,
        ["2025 Birthday Butterfly"] = true,
        ["Onza"] = true,
        ["Snorgle"] = true,
        ["Borhyaena Gigantica"] = true,
        ["Piranha"] = true,
        ["Halloween Black Mummy Cat"] = true,
        ["Toucan"] = true,
        ["Beluga Whale"] = true,
        ["Orca"] = true,
        ["Ehecatl"] = true,
        ["Icy Porcupine"] = true,
        ["Ratatoskr"] = true,
        ["Gibbon"] = true,
        ["Wren"] = true,
        ["Frozen Penguin"] = true,
        ["Bali Starling"] = true,
        ["Angler Fish"] = true,
        ["Ginger Cat"] = true,
        ["Sandfish"] = true,
        ["Lunar Tiger"] = true,
        ["Bakeneko"] = true,
        ["Snowy Mammoth"] = true,
        ["Frankenfeline"] = true,
        ["Sado Mole"] = true,
        ["Starfish"] = true,
        ["Bullfrog"] = true,
        ["Bluebottle Fly"] = true,
        ["Island Tarsier"] = true,
        ["Amber Butterfly"] = true,
        ["Hopbop"] = true,
        ["Maleo Bird"] = true,
        ["Stingray"] = true,
        ["Pomeranian"] = true,
        ["Garden Snake"] = true,
        ["Armadillo"] = true,
        ["Capuchin Monkey"] = true,
        ["Kid Goat"] = true,
        ["Bandicoot"] = true,
        ["Ox"] = true,
        ["Mosquito"] = true,
        ["Waffle Wyrm"] = true,
        ["Ground Sloth"] = true,
        ["Mole"] = true,
        ["Ghost Wolf"] = true,
        ["Velociraptor"] = true,
        ["Tawny Frogmouth"] = true,
        ["Angelfish"] = true,
        ["Wolpertinger"] = true,
        ["Black Marlin"] = true,
        ["Tasmanian Tiger"] = true,
        ["Black Moon Bear"] = true,
        ["Brachiosaurus"] = true,
        ["Shetland Pony Dark Brown"] = true,
        ["Dingo"] = true,
        ["Sea Skeleton Panda"] = true,
        ["Birthday Butterfly 2024"] = true,
        ["Kaijunior"] = true,
        ["Red Cardinal"] = true,
        ["Crab"] = true,
        ["Rat"] = true,
        ["Gila Monster"] = true,
        ["Persian Cat"] = true,
        ["Rattlesnake"] = true,
        ["Classic Teapot"] = true,
        ["Kelp Crewmate"] = true,
        ["Halloween Blue Scorpion"] = true,
        ["Hammerhead Shark"] = true,
        ["Moonpine"] = true,
        ["Emperor Shrimp"] = true,
        ["Zeopod"] = true,
        ["Yellow-Lipped Sea Krait"] = true,
        ["Show Pony"] = true,
        ["Bobageist"] = true,
        ["Banded Palm Civet"] = true,
        ["Ghost"] = true,
        ["Gorilla"] = true,
        ["Bat"] = true,
        ["Rodeo Bull"] = true,
        ["Dotted Eggy"] = true,
        ["Rhino Beetle"] = true,
        ["Fossa"] = true,
        ["Lionfish"] = true,
        ["Robin"] = true,
        ["Kirin"] = true,
        ["Blue Jay"] = true,
        ["Lunar Ox"] = true,
        ["Bee"] = true,
        ["Black-Footed Ferret"] = true,
        ["Cocoadile"] = true,
    }

    -- Exactly the 11 eggs requested; our eggs continue to count normally.
    local ignoredIncomingEggNames = {
        ["Cracked Egg"] = true,
        ["Basic Egg"] = true,
        ["Throwback Egg"] = true,
        ["Pet Egg"] = true,
        ["Fairytale Egg"] = true,
        ["Endangered Egg"] = true,
        ["Retired Egg"] = true,
        ["Royal Egg"] = true,
        ["Aztec Egg"] = true,
        ["Admin Abuse Egg"] = true,
        ["Crystal Egg"] = true,
    }

    for _, names in ipairs({commonNames, customUnwantedNames, minimumPotionIncomingNames, ignoredIncomingEggNames}) do
        for name, enabled in pairs(table.clone(names)) do names[normalize(name)] = enabled end
    end

    local function rarityText(value)
        return Runtime.catalogRarity(value)
    end

    function CommonPetFilter.isCommon(item)
        if type(item) ~= "table" or tostring(item.category or "") ~= "pets" then return false end
        local db = getItemDB(item)
        local p = type(item.properties) == "table" and item.properties or {}
        local sources = {item, p, type(db) == "table" and db or {}}
        for _, source in ipairs(sources) do
            local fields = {"rarity", "pet_rarity", "petRarity", "rarity_name", "rarityName"}
            for _, field in ipairs(fields) do
                local rarity = rarityText(source[field])
                if rarity then return rarity == "common" end
            end
        end
        return commonNames[normalize(getItemName(item))] == true
    end

    function CommonPetFilter.isCustomUnwanted(item)
        if
            type(item) ~= "table"
            or tostring(item.category or "") ~= "pets"
        then
            return false
        end

        local name =
            normalize(
                getItemName(item)
            )

        return customUnwantedNames[name] == true
    end

    function CommonPetFilter.isBaseUnwanted(item)
        return
            CommonPetFilter.isCommon(item)
            or CommonPetFilter.isCustomUnwanted(item)
    end

    function CommonPetFilter.hasPotion(item)
        if type(item) ~= "table" then
            return false
        end

        local p =
            type(item.properties) == "table"
            and item.properties
            or {}

        return
            p.flyable == true
            or p.rideable == true
    end

    -- Use exactly the spelling aliases already supported by price lookup.
    -- aliases() preserves meaningful parenthetical qualifiers and never
    -- turns Cat into Kitty Bat or Cocoadile into Crocodile.
    local function incomingNameMatches(names, item)
        for name in pairs(aliases(getItemName(item))) do
            if names[name] == true then return true end
        end
        return false
    end

    function CommonPetFilter.isIgnoredIncomingEgg(item)
        return type(item) == "table"
            and (item.category == "pets" or item.category == "eggs")
            and incomingNameMatches(ignoredIncomingEggNames, item)
    end

    function CommonPetFilter.requiresIncomingPotion(item)
        return type(item) == "table"
            and item.category == "pets"
            and incomingNameMatches(minimumPotionIncomingNames, item)
    end

    function CommonPetFilter.shouldIgnoreIncoming(item)
        if CommonPetFilter.requiresIncomingPotion(item) and not CommonPetFilter.hasPotion(item) then
            return true, "LISTED PET NEEDS F/R"
        end
        return false, nil
    end

    function CommonPetFilter.shouldBypassOurMinimum(item)
        return CommonPetFilter.isBaseUnwanted(item)
    end
end

-- Exact hard block: this item is never counted or accepted on either side.
local HARD_BLOCKED_ITEMS = {
    trikestroller = true,
}

local function isHardBlockedItem(item)
    return HARD_BLOCKED_ITEMS[normalize(getItemName(item))] == true
end

-- Owner-requested exclusions. Catalog prices remain untouched.
-- Cookie/Cokkie are excluded in every category and letter case.
-- White Chef Hat remains excluded only in Pet Wear.
-- Neither may leave our inventory or supply incoming trade credit.
function Runtime.isExcludedTradeItem(item)
    item=Runtime.resolveItem(item)
    if type(item)~="table" then return false end
    local source=ADOPT_TO_AMVGG[item.category] or item.category
    local name=normalize(getItemName(item))
    return name=="cookie" or name=="cokkie" or (source=="petwear" and name=="whitechefhat")
end

local function variantColor(v)
    if v:find("M", 1, true) then
        return C.PURPLE
    end

    if v:find("N", 1, true) then
        return C.GREEN
    end

    if v ~= "" and v ~= "NP" then
        return C.ACCENT
    end

    return C.GREEN
end


--============================================================
-- HTTP
--============================================================

local REQUEST =

    rawget(
        ENV,
        "request"
    )

    or rawget(
        ENV,
        "http_request"
    )


if
    not REQUEST
    and syn
then

    REQUEST =
        syn.request
end


if
    not REQUEST
    and http
then

    REQUEST =
        http.request
end


function Runtime.runBounded(fn, seconds, current, allowStopped, permissionScope)
    local operation = {done=false, abandoned=false}
    Runtime.boundedChildren = Runtime.boundedChildren or setmetatable({}, {__mode="k"})
    local parent, thread = coroutine.running(), nil
    local function unlink()
        local siblings = parent and Runtime.boundedChildren[parent]
        if siblings and thread then
            siblings[thread] = nil
            if next(siblings) == nil then Runtime.boundedChildren[parent] = nil end
        end
    end
    local function invoke()
        local result = table.pack(pcall(fn))
        if permissionScope~="HTTP" then Runtime.observeProtectedResult(result) end
        operation.done = true
        if not operation.abandoned then operation.result = result end
        unlink()
    end
    local spawn=allowStopped and Runtime.nativeTask and Runtime.nativeTask.spawn or Runtime.task.spawn
    if type(spawn)=="function" then thread=spawn(invoke)
    else thread=coroutine.create(invoke) coroutine.resume(thread) end
    if parent and type(thread) == "thread" and coroutine.status(thread) ~= "dead" then
        local siblings = Runtime.boundedChildren[parent] or {}
        Runtime.boundedChildren[parent] = siblings
        siblings[thread] = true
    end
    local function abandon(reason)
        operation.abandoned, operation.result = true, nil
        if thread then Runtime.cancelBounded(thread) end
        unlink()
        return false, reason
    end
    local deadline = os.clock() + seconds
    for _ = 1, math.ceil(seconds / .05) + 2 do
        if (allowStopped~=true and not Runtime.alive()) or (current and not current()) then return abandon("OPERATION CANCELLED") end
        if operation.done then
            unlink()
            local result = operation.result
            if not result then return false, "OPERATION CANCELLED" end
            return table.unpack(result, 1, result.n)
        end
        if os.clock() >= deadline then return abandon("OPERATION TIMEOUT") end
        Runtime.task.wait(.05)
    end
    return abandon("OPERATION TIMEOUT")
end

function Runtime.isPermissionError(reason)
    if type(reason)~="string" then return false end
    local message=reason:lower()
    return message:find("lacking capability",1,true)~=nil or message:find("missing capability",1,true)~=nil
end

function Runtime.cancelAcceptanceOnPermission()
    if Runtime.handlingPermissionCancellation or type(Runtime.beginAcceptanceCancellation)~="function" then return end
    Runtime.handlingPermissionCancellation=true
    local worker=coroutine.create(function()
        Runtime.beginAcceptanceCancellation("Client permission unavailable")
    end)
    local ok,why=coroutine.resume(worker)
    if coroutine.status(worker)~="dead" then
        if type(coroutine.close)=="function" then pcall(coroutine.close,worker) end
    end
    if not ok then Runtime.permissionCancellationError=tostring(why) end
    Runtime.handlingPermissionCancellation=nil
end

-- Only an explicit local OFF -> ON permits a fresh permission attempt.
-- This does not grant capabilities. Another denial immediately blocks again.
function Runtime.retryPermissionAfterEnable()
    if not Runtime.permissionRetryArmed or not Runtime.alive() then return false end
    Runtime.permissionRetryArmed=nil
    Runtime.permissionFailure,Runtime.deniedRemotes=nil,nil
    local state=Runtime.autoController
    if state and state.blocked=="CLIENT PERMISSION" then state.blocked=nil end
    Runtime.autoControllerNextStart=0
    local pending=Runtime.stopAcceptance
    if pending and not pending.finished then
        for _,call in pairs(pending.calls or {}) do
            if call.done and call.permissionDenied then call.permissionDenied=nil call.since=-math.huge end
        end
    end
    return true
end

function Runtime.recordPermissionError(reason, remote)
    if not Runtime.isPermissionError(reason) then return false end
    local message=tostring(reason):sub(1,2000)
    Runtime.permissionFailure=Runtime.permissionFailure or message
    if remote then
        Runtime.deniedRemotes=Runtime.deniedRemotes or {}
        Runtime.deniedRemotes[remote]=message
    end
    Runtime.cancelAcceptanceOnPermission()
    local state=Runtime.autoController
    if state and type(Runtime.autoControllerFailure)=="function" then
        pcall(Runtime.autoControllerFailure,state,message)
    else
        Runtime.autoControllerLastError,Runtime.autoControllerLastTrace=message,message
    end
    return true
end

-- Input is the packed result of pcall/coroutine.resume, including adapters
-- that return false, reason instead of raising an exception.
function Runtime.observeProtectedResult(result, remote)
    if type(result)~="table" then return false end
    local reason
    if result[1]==false then reason=result[2]
    elseif result[1]==true and (result[2]==false or result[2]==nil) then reason=result[3] end
    return Runtime.recordPermissionError(reason,remote)
end

function Runtime.remotePermissionAllowed(remote, protective)
    return not (Runtime.deniedRemotes and Runtime.deniedRemotes[remote])
        and (Runtime.permissionFailure==nil or protective==true)
end


function Runtime.cancelBounded(thread)
    local children = Runtime.boundedChildren and Runtime.boundedChildren[thread]
    if children then
        Runtime.boundedChildren[thread] = nil
        for child in pairs(children) do Runtime.cancelBounded(child) end
    end
    if type(thread) == "thread" and coroutine.status(thread) ~= "dead" then
        if type(Runtime.task.cancel) == "function" then pcall(Runtime.task.cancel, thread) end
        if coroutine.status(thread)~="dead" and type(coroutine.close)=="function" then pcall(coroutine.close,thread) end
    end
    if Runtime.jobs then Runtime.jobs[thread] = nil end
end


-- Both GET transports share one overall budget, but the primary cannot
-- consume the fallback's reserved time. Late abandoned results are ignored.
function Runtime.httpTransportPair(primary, fallback, seconds, current)
    local deadline=os.clock()+seconds
    local function valid() return Runtime.alive() and current() and os.clock()<deadline end
    if not valid() then return nil,0 end
    if primary then
        local ok,value,status=Runtime.runBounded(primary,math.min(3,seconds*.4),valid,false,"HTTP")
        if not valid() then return nil,0 end
        if ok and (value~=nil or status==429) then return value,status or 200 end
    end
    local remaining=deadline-os.clock()
    if remaining<=.05 or not valid() then return nil,0 end
    local ok,value,status=Runtime.runBounded(fallback,remaining,valid,false,"HTTP")
    if ok and valid() then return value,status or 200 end
    Runtime.lastHTTPError=tostring(value or "HTTP DEADLINE / CANCELLED")
    return nil,0
end

local function httpGet(url, headers)
    local generation=Runtime.priceRefreshGeneration
    local deadline=os.clock()+8
    local function current() return Runtime.priceRefreshGeneration==generation and os.clock()<deadline end
    local primary
    if type(REQUEST)=="function" then
        primary=function()
            local response=REQUEST({Url=url,URL=url,Method="GET",Headers=headers or {}})
            if not current() then return nil,0 end
            if type(response)=="string" and response:find("%S") then return response,200 end
            if type(response)=="table" then
                local body=response.Body or response.body
                local status=tonumber(response.StatusCode or response.Status or response.status_code) or 0
                if status==429 then return nil,429 end -- Respect origin rate limits.
                if status>=200 and status<400 and type(body)=="string" and body:find("%S") then return body,status end
            end
            return nil,0
        end
    end
    return Runtime.httpTransportPair(primary,function()
        if not current() then return nil,0 end
        local body=game:HttpGet(url,true)
        if type(body)=="string" and body:find("%S") then return body,200 end
        return nil,0
    end,8,current)
end

--============================================================
-- JSON EXTRACT
--============================================================

local function extractObject(
    body,
    startPosition
)

    local depth =
        0

    local inString =
        false

    local escaped =
        false

    for i =
        startPosition,
        #body
    do

        local byte =
            string.byte(
                body,
                i
            )

        if inString then

            if escaped then

                escaped =
                    false

            elseif byte == 92 then

                escaped =
                    true

            elseif byte == 34 then

                inString =
                    false
            end

        else

            if byte == 34 then

                inString =
                    true

            elseif byte == 123 then

                depth =
                    depth
                    + 1

            elseif byte == 125 then

                depth =
                    depth
                    - 1

                if depth == 0 then

                    return

                        body:sub(
                            startPosition,
                            i
                        ),

                        i
                end
            end
        end
    end

    return nil
end


--============================================================
-- AMVGG PARSER
--============================================================

local function validEntry(object)
    return type(object) == "table" and type(object.name) == "string"
        and object.name ~= "" and Runtime.priceFieldsValid(object)
end

local function merge(
    target,
    source
)

    for key,
        value in pairs(
            source
        )
    do

        if value ~= nil then

            target[key] =
                value
        end
    end
end


function Runtime.decodeAMVGGBody(body)
    local chunks = {}
    for start in body:gmatch('self%.__next_f%.push%(%s*%[%s*1%s*,%s*()"') do
        local escaped = false
        for index = start + 1, #body do
            local byte = body:byte(index)
            if escaped then
                escaped = false
            elseif byte == 92 then
                escaped = true
            elseif byte == 34 then
                local ok, chunk = pcall(function()
                    return HttpService:JSONDecode(body:sub(start, index))
                end)
                if ok and type(chunk) == "string" then chunks[#chunks + 1] = chunk end
                break
            end
        end
    end
    return #chunks > 0 and table.concat(chunks) or body
end

local function parseBody(body)
    local database, count = {}, 0
    if type(body) ~= "string" then return database, count end
    body = Runtime.decodeAMVGGBody(body)
    local cursor, scanned = 1, 0
    while cursor <= #body do
        -- Allow whitespace and a different first property. Invalid containers
        -- are traversed so that nested catalog entries are still discovered.
        local position = body:find('{%s*"[^"\\]+"%s*:', cursor)
        if not position then break end
        local jsonText, ending = extractObject(body, position)
        local ok, object = false, nil
        if jsonText then
            ok, object = pcall(function() return HttpService:JSONDecode(jsonText) end)
        end
        if ok and validEntry(object) then
            local key = normalize(object.name)
            if key ~= "" then
                local previous = database[key]
                if not previous then
                    database[key], count = shallowCopy(object), count + 1
                elseif previous.__ambiguous then
                    database[key]=Runtime.quarantineCatalogEntry(previous, object)
                elseif (previous.id ~= nil and object.id ~= nil and tostring(previous.id) ~= tostring(object.id))
                    or Runtime.catalogFieldsConflict(previous, object) then
                    database[key]=Runtime.quarantineCatalogEntry(previous, object)
                else
                    merge(previous, object)
                end
            end
            cursor = ending + 1
        else
            cursor = position + 1
        end
        scanned += 1
        if scanned % 200 == 0 then
            Runtime.task.wait()
            if not Runtime.alive() then return {}, 0 end
        end
    end
    return database, count
end


--============================================================
-- AMVGG
--============================================================

local AMVGG = {

    loading =
        false,

    ready =
        false,

    error =
        nil,

    version =
        0,

    categories =
        {},

    counts =
        {},

    total =
        0,

    lastRefresh =
        0,
}


local CATEGORY_URLS = {

    "pets",
    "eggs",
    "petwear",
    "strollers",
    "food",
    "vehicles",
    "toys",
    "gifts",
    "stickers",
    "houses",
}


local function loadCategory(slug)
    local generation = Runtime.priceRefreshGeneration
    local token = tostring(os.time()) .. tostring(math.random(100000, 999999))
    local attempts = {
        {url="https://amvgg.com/values/" .. slug .. "?_rsc=" .. token, headers={RSC="1"}},
        {url="https://amvgg.com/values/" .. slug .. "?v=" .. token, headers={}},
        {url="https://amvgg.com/values/" .. slug, headers={}},
    }
    local evidence, lastStatus = {}, 0
    for _, attempt in ipairs(attempts) do
        if not Runtime.alive() or Runtime.priceRefreshGeneration ~= generation then return {}, 0, lastStatus end
        local body, status = httpGet(attempt.url, attempt.headers)
        if not Runtime.alive() or Runtime.priceRefreshGeneration ~= generation then return {}, 0, status end
        lastStatus = status
        if status == 429 then Runtime.catalogRecoveryEvidence[slug]=nil return {}, 0, status end
        if status >= 200 and status < 400 and type(body) == "string" then
            local database, count = parseBody(body)
            local fingerprint, valuationFingerprint, healthy = Runtime.catalogFingerprint(slug, database, count, true)
            if fingerprint then
                local key = fingerprint .. "\nVALUES=" .. valuationFingerprint
                evidence[key] = (evidence[key] or 0) + 1
                Runtime.catalogVerified[database] = {slug=slug, fingerprint=fingerprint, valuationFingerprint=valuationFingerprint, sources=evidence[key]}
                Runtime.noteCatalogRecovery(slug,database,count,fingerprint,valuationFingerprint,healthy,evidence[key],generation)
                -- Only an identical verified catalog may reuse one response.
                -- Changes to values, demand or coverage require two matching
                -- response formats from AMVGG, including on the first load.
                if Runtime.catalogComplete(slug, database, count) then return database, count, status end
            else
                Runtime.catalogRecoveryEvidence[slug]=nil
            end
        end
        if not (status>=200 and status<400 and type(body)=="string") then Runtime.catalogRecoveryEvidence[slug]=nil end
        Runtime.task.wait(.12)
    end
    return {}, 0, lastStatus
end


local function refresh(onlyDue)
    if not Runtime.alive() then return false end
    if AMVGG.loading then
        local started = Runtime.priceRefreshStarted
        if not started then Runtime.priceRefreshStarted=os.clock() return false end
        if os.clock()-started<125 then return false end
        Runtime.priceRefreshGeneration=(Runtime.priceRefreshGeneration or 0)+1
        AMVGG.loading,Runtime.priceRefreshStarted=false,nil
    end
    Runtime.priceRefreshGeneration=(Runtime.priceRefreshGeneration or 0)+1
    local generation=Runtime.priceRefreshGeneration
    Runtime.priceCatalogNames=CATEGORY_URLS
    local targets,selected={},{}
    for _,slug in ipairs(CATEGORY_URLS) do
        if not onlyDue or Runtime.categoryRefreshAt(slug)<=os.clock() then
            targets[#targets+1]=slug selected[slug]=true
        end
    end
    if #targets==0 then return true end
    Runtime.priceRefreshStarted,Runtime.lastHTTPError=os.clock(),nil
    AMVGG.loading=true
    local workers={}
    local function current() return Runtime.priceRefreshGeneration==generation end
    local ok,snapshot,failure=Runtime.runBounded(function()
        local categories,counts,failed={},{},{}
        local nextIndex,completed=0,0
        local function worker()
            while Runtime.alive() and current() do
                nextIndex+=1 local slug=targets[nextIndex]
                if not slug then return end
                local loaded,database,count,status=pcall(loadCategory,slug)
                if not Runtime.alive() or not current() then return end
                if loaded and Runtime.catalogComplete(slug,database,count) then categories[slug],counts[slug]=database,count
                else failed[slug]=tostring(loaded and status or database) end
                completed+=1 Runtime.task.wait()
            end
        end
        if type(Runtime.task.spawn)=="function" then
            for _=1,math.min(3,#targets) do workers[#workers+1]=Runtime.task.spawn(worker) end
            while completed<#targets and Runtime.alive() and current() do Runtime.task.wait(.05) end
        else worker() end
        if not Runtime.alive() or not current() then return nil,"SESSION STOPPED" end
        if completed~=#targets then return nil,"REFRESH INCOMPLETE" end
        return {categories=categories,counts=counts,failed=failed}
    end,120,current)
    local owns=current()
    if owns then Runtime.priceRefreshGeneration=generation+1 end
    for _,thread in ipairs(workers) do Runtime.cancelBounded(thread) end
    if not owns then return false end
    AMVGG.loading,Runtime.priceRefreshStarted=false,nil
    if not Runtime.alive() then return false end
    AMVGG.categoryState=AMVGG.categoryState or {}
    AMVGG.categories,AMVGG.counts=AMVGG.categories or {},AMVGG.counts or {}
    local categories,counts=table.clone(AMVGG.categories),table.clone(AMVGG.counts)
    local anyReady,changed,total=false,false,0
    local failures={}
    for _,slug in ipairs(CATEGORY_URLS) do
        local state=AMVGG.categoryState[slug] or {version=0}
        local database=ok and snapshot and snapshot.categories[slug]
        if selected[slug] and database then
            local identity,valuation=Runtime.catalogFingerprint(slug,database,snapshot.counts[slug])
            local oldIdentity,oldValuation=Runtime.catalogFingerprint(slug,categories[slug] or {},counts[slug] or 0)
            local differs=not state.ready or identity~=oldIdentity or valuation~=oldValuation
            if differs then state.version+=1 changed=true categories[slug]=database end
            counts[slug]=snapshot.counts[slug]
            local reduced=Runtime.catalogReducedProof[database]
            if reduced then
                Runtime.catalogRecoveredMinimum[slug]=counts[slug]
                state.coverageNote="REDUCED CATALOG RECONFIRMED: "..tostring(counts[slug]).." records; missing prices UNKNOWN"
            elseif Runtime.catalogRecoveredMinimum[slug] and counts[slug]>Runtime.catalogRecoveredMinimum[slug] then
                Runtime.catalogRecoveredMinimum[slug]=counts[slug]
                state.coverageNote=nil
            end
            state.ready,state.stale,state.error,state.checkedAt=true,false,nil,os.clock()
            state.nextAttemptAt=state.checkedAt+Runtime.priceRefreshInterval()
        elseif selected[slug] then
            state.stale=true
            state.nextAttemptAt=os.clock()+30
            state.error=tostring(ok and snapshot and snapshot.failed[slug] or failure or snapshot or "LOAD FAILED")
        end
        if state.stale then failures[#failures+1]=slug.."("..tostring(state.error)..")" end
        AMVGG.categoryState[slug]=state
        if state.ready and not state.stale then anyReady=true end
        total+=counts[slug] or 0
    end
    AMVGG.categories,AMVGG.counts,AMVGG.total=categories,counts,total
    AMVGG.ready,AMVGG.dataStale=anyReady,not anyReady
    AMVGG.partialStale=#failures>0
    AMVGG.error=#failures>0 and ("REFRESH FAILED: "..table.concat(failures,", ")) or nil
    if changed then AMVGG.version+=1 end
    AMVGG.lastRefresh=os.time()
    if not onlyDue then Runtime.lastRefreshClock=os.clock() end
    Runtime.priceRetryAt=nil
    for _,state in pairs(AMVGG.categoryState) do
        if state.stale and state.nextAttemptAt then Runtime.priceRetryAt=math.min(Runtime.priceRetryAt or math.huge,state.nextAttemptAt) end
    end
    return #failures==0
end

--============================================================

-- AMVGG LOOKUP
--============================================================

local function findCategory(slug, itemName)
    local category = AMVGG.categories[slug]
    if type(category) ~= "table" then return nil end
    local exact = normalize(itemName)
    local direct = category[exact]
    if type(direct) == "table" and direct.__ambiguous then return nil, nil, "AMBIGUOUS" end
    if type(direct) == "table" and type(direct.name) == "string" and normalize(direct.name) == exact then
        return direct, exact
    end
    Runtime.lookupIndexes = Runtime.lookupIndexes or {}
    local version = AMVGG.version
    local index = Runtime.lookupIndexes[slug]
    if not index or index.database ~= category or index.version ~= version then
        index = {database=category, version=version, exact={}, aliases={}}
        local function insert(map, name, entry, key)
            local previous = map[name]
            if previous == false then return end
            if previous and previous.entry ~= entry then map[name] = false
            else map[name] = {entry=entry, key=key} end
        end
        local scanned = 0
        for key, entry in pairs(category) do
            if type(entry) == "table" and type(entry.name) == "string" then
                if entry.__ambiguous then
                    index.exact[normalize(entry.name)] = false
                else
                    insert(index.exact, normalize(entry.name), entry, key)
                    for name in pairs(aliases(entry.name)) do insert(index.aliases, name, entry, key) end
                end
            end
            scanned += 1
            if scanned % 64 == 0 then
                Runtime.task.wait()
                if not Runtime.alive() or AMVGG.categories[slug] ~= category or AMVGG.version ~= version then return nil end
            end
        end
        Runtime.lookupIndexes[slug] = index
        Runtime.lookupIndexBuilds = (Runtime.lookupIndexBuilds or 0) + 1
    end
    local found = index.exact[exact]
    if found == false then return nil, nil, "AMBIGUOUS" end
    if found then return found.entry, found.key end
    -- Missing names are constant-time lookups after one indexed catalog pass.
    for name in pairs(aliases(itemName)) do
        local candidate = index.aliases[name]
        if candidate == false then return nil, nil, "AMBIGUOUS" end
        if candidate then
            if found and found.entry ~= candidate.entry then return nil, nil, "AMBIGUOUS" end
            found = candidate
        end
    end
    if found then return found.entry, found.key end
    return nil
end



-- Read-only baseline verified against all ten public AMVGG catalogs on 2026-10-06.
Runtime.catalogMinimum = {pets=786, eggs=44, petwear=237, strollers=35, food=51,
    vehicles=199, toys=93, gifts=32, stickers=71, houses=37}
Runtime.catalogVerified = setmetatable({}, {__mode="k"})
Runtime.catalogReducedProof=setmetatable({}, {__mode="k"})
Runtime.catalogRecoveryEvidence={}
Runtime.catalogRecoveredMinimum={}
function Runtime.catalogCoverageFloor(slug)
    return math.max(1,math.floor((Runtime.catalogRecoveredMinimum[slug] or Runtime.catalogMinimum[slug] or 1)*.9),
        math.floor(((AMVGG.counts or {})[slug] or 0)*.9))
end
function Runtime.catalogFingerprint(slug, database, count, evidenceOnly)
    if type(database) ~= "table" or not num(count) or count % 1 ~= 0 then return nil end
    local identities, valuations, seen, actual, healthy = {}, {}, {}, 0, 0
    for key, entry in pairs(database) do
        if type(entry) ~= "table" or type(entry.name) ~= "string" then return nil end
        if entry.__ambiguous then
            if not Runtime.catalogQuarantineValid(entry) or normalize(entry.name)~=key then return nil end
        else
            if not Runtime.priceFieldsValid(entry) then return nil end
            -- Keep unsupported records as unpriced identities. They do not
            -- count toward healthy coverage and cannot become tradable, but
            -- a single new schema must not invalidate all other prices.
            if not Runtime.catalogPriceValid or Runtime.catalogPriceValid(slug, entry) then healthy+=1 end
        end
        local identity = entry.id ~= nil and "id:" .. tostring(entry.id) or "name:" .. tostring(key)
        if seen[identity] then return nil end
        seen[identity], actual = true, actual + 1
        identities[#identities + 1] = identity
        valuations[#valuations + 1] = string.format("%q:%s", identity, Runtime.catalogEntryFingerprint(entry))
    end
    if actual~=count or healthy<math.max(1,math.floor(count*.9)) then return nil end
    table.sort(identities)
    table.sort(valuations)
    local identity,valuation=table.concat(identities,"|"),table.concat(valuations,"|")
    if healthy<Runtime.catalogCoverageFloor(slug) and not evidenceOnly then
        local proof=Runtime.catalogReducedProof[database]
        if not proof or proof.slug~=slug or proof.identity~=identity or proof.valuation~=valuation
            or proof.count~=count or proof.healthy~=healthy then return nil end
    end
    return identity,valuation,healthy
end

-- A reduced snapshot is a change in availability, never proof that missing
-- records are worth zero. Missing IDs stay UNKNOWN and cannot be traded.
function Runtime.noteCatalogRecovery(slug,database,count,identity,valuation,healthy,sources,generation)
    if not Runtime.alive() or generation~=Runtime.priceRefreshGeneration then return end
    if healthy>=Runtime.catalogCoverageFloor(slug) then Runtime.catalogRecoveryEvidence[slug]=nil return end
    local key=identity.."\nVALUES="..valuation
    local prior=Runtime.catalogRecoveryEvidence[slug]
    if not prior or prior.key~=key then
        prior={key=key} Runtime.catalogRecoveryEvidence[slug]=prior
    end
    if sources<3 or generation==nil then return end
    local now=os.clock()
    if prior.generation~=generation then
        if prior.generation~=nil and now-prior.observedAt>=30 and now-prior.observedAt<=300 then
            Runtime.catalogReducedProof[database]={slug=slug,identity=identity,valuation=valuation,
                count=count,healthy=healthy,firstObservedAt=prior.observedAt,confirmedAt=now}
        elseif prior.generation==nil or now-prior.observedAt>300 then
            prior.generation,prior.observedAt=generation,now
        end
    end
end

function Runtime.catalogComplete(slug, database, count)
    local fingerprint, valuationFingerprint = Runtime.catalogFingerprint(slug, database, count)
    if not fingerprint then return false end
    local byID = {}
    for _, entry in pairs(database) do if entry.id ~= nil then byID[tostring(entry.id)] = true end end
    local old = AMVGG.categories[slug] or {}
    local changed = count < math.max(Runtime.catalogRecoveredMinimum[slug] or Runtime.catalogMinimum[slug] or 1, (AMVGG.counts or {})[slug] or 0)
    for key, previous in pairs(old) do
        if previous.id ~= nil then
            if not byID[tostring(previous.id)] then changed = true end
        elseif not database[key] then
            changed = true -- Missing unkeyed names still require corroboration.
        end
    end
    local oldFingerprint, oldValuation = Runtime.catalogFingerprint(slug, old, (AMVGG.counts or {})[slug] or 0)
    if not changed and oldFingerprint == fingerprint and oldValuation == valuationFingerprint then return true end
    local verified = Runtime.catalogVerified[database]
    return verified ~= nil and verified.slug == slug and verified.fingerprint == fingerprint and verified.valuationFingerprint == valuationFingerprint and verified.sources >= 2
end


local function findAMVGG(item)
    item = Runtime.resolveItem(item)

    if type(item) ~= "table" then
        return nil
    end

    local itemName =
        getItemName(
            item
        )

    if item.category == "pets" then

        if
            itemName:
            lower():
            find(
                "egg",
                1,
                true
            )
        then

            local egg, _, reason = findCategory("eggs", itemName)
            if reason == "AMBIGUOUS" then return nil end

            if egg then

                return
                    egg,
                    "eggs"
            end
        end

        local pet, _, reason = findCategory("pets", itemName)
        if reason == "AMBIGUOUS" then return nil end

        if pet then

            return
                pet,
                "pets"
        end

        local egg =
            findCategory(
                "eggs",
                itemName
            )

        if egg then

            return
                egg,
                "eggs"
        end

        return nil
    end

    local slug =
        ADOPT_TO_AMVGG[
            item.category
        ]

    if not slug then
        return nil
    end

    local entry, _, lookupReason = findCategory(slug, itemName)
    if not entry and lookupReason ~= "AMBIGUOUS" then
        local canonical = Runtime.catalogNameAlias(item)
        if canonical and canonical ~= itemName then
            entry = findCategory(slug, canonical)
        end
    end

    if entry then

        return
            entry,
            slug
    end

    return nil
end



-- Live AMVGG rarity metadata, when present, is stronger than the fallback list.
do
    local fallbackIsCommon =
        CommonPetFilter.isCommon

    CommonPetFilter.isCommon =
        function(item)
            if
                type(item) ~= "table"
                or tostring(item.category or "") ~= "pets"
            then
                return false
            end

            local entry, source =
                findAMVGG(item)

            if type(entry) == "table" and source == "pets" then
                local candidates = {entry.rarity, entry.pet_rarity, entry.petRarity, entry.rarity_name, entry.rarityName}
                local recognized = {common=true, uncommon=true, rare=true, ultrarare=true, legendary=true}
                for index = 1, 5 do
                    local rarity = candidates[index]
                    if type(rarity) == "table" then rarity = rarity.name or rarity.Name or rarity.value or rarity.Value end
                    if type(rarity) == "string" then
                        local key = normalize(rarity)
                        if recognized[key] then return key == "common" end
                    end
                end
            end

            return fallbackIsCommon(item)
        end
end


--============================================================
-- AMVGG V11.6.2 VARIANT VALUE ENGINE
-- Exact calculator logic restored from the proven V11.6.2 build.
-- Supports: NP R F FR N NR NF NFR M MR MF MFR.
--============================================================

function Runtime.variantlessItem(item)
    local entry, source = findAMVGG(item)
    return entry ~= nil and source == "eggs"
end

local MULTIPLIERS = {

    [0] = {
        NP=0.08,R=0.5,F=0.6,
        NNP=0.21,NR=0.6,NF=0.75,
        MNP=0.45,MR=0.65,MF=0.775
    },

    [1] = {
        NP=0.08,R=0.5,F=0.6,
        NNP=0.35,NR=0.725,NF=0.79,
        MNP=0.55,MR=0.675,MF=0.8
    },

    [2] = {
        NP=0.1,R=0.525,F=0.625,
        NNP=0.425,NR=0.75,NF=0.8,
        MNP=0.65,MR=0.75,MF=0.81
    },

    [3] = {
        NP=0.125,R=0.6,F=0.65,
        NNP=0.55,NR=0.8,NF=0.81,
        MNP=0.725,MR=0.8,MF=0.85
    },

    [4] = {
        NP=0.166,R=0.65,F=0.7,
        NNP=0.625,NR=0.81,NF=0.82,
        MNP=0.75,MR=0.825,MF=0.86
    },

    [5] = {
        NP=0.2,R=0.675,F=0.725,
        NNP=0.675,NR=0.82,NF=0.83,
        MNP=0.775,MR=0.85,MF=0.89
    },

    [6] = {
        NP=0.3,R=0.7,F=0.75,
        NNP=0.725,NR=0.85,NF=0.87,
        MNP=0.825,MR=0.9,MF=0.925
    },

    [7] = {
        NP=0.45,R=0.725,F=0.775,
        NNP=0.75,NR=0.9,NF=0.91,
        MNP=0.85,MR=0.92,MF=0.95
    },

    [8] = {
        NP=0.55,R=0.75,F=0.8,
        NNP=0.77,NR=0.9,NF=0.915,
        MNP=0.875,MR=0.93,MF=0.96
    },

    [9] = {
        NP=0.67,R=0.825,F=0.85,
        NNP=0.85,NR=0.925,NF=0.94,
        MNP=0.925,MR=0.95,MF=0.975
    },

    [10] = {
        NP=0.8,R=0.9,F=0.92,
        NNP=0.925,NR=0.96,NF=0.97,
        MNP=1.05,MR=0.98,MF=0.99
    },

    [11] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=1,NR=0.98,NF=0.985,
        MNP=1.05,MR=1,MF=1
    },

    [12] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=1.03,NR=0.98,NF=0.985,
        MNP=1.1,MR=1,MF=1
    },

    [19] = {
        NP=0.775,R=0.875,F=0.9,
        NNP=0.9,NR=0.95,NF=0.975,
        MNP=0.975,MR=0.985,MF=0.992
    },

    [20] = {
        NP=0.775,R=0.875,F=0.9,
        NNP=0.9,NR=0.95,NF=0.975,
        MNP=1,MR=0.985,MF=0.992
    },

    [21] = {
        NP=0.75,R=0.86,F=0.875,
        NNP=0.88,NR=0.93,NF=0.95,
        MNP=1,MR=0.98,MF=0.99
    },

    [22] = {
        NP=0.75,R=0.86,F=0.875,
        NNP=0.88,NR=0.93,NF=0.95,
        MNP=0.97,MR=0.98,MF=0.99
    },

    [23] = {
        NP=0.7,R=0.8,F=0.85,
        NNP=0.85,NR=0.9,NF=0.93,
        MNP=0.95,MR=0.965,MF=0.985
    },

    [33] = {
        NP=0.15,R=0.6,F=0.65,
        NNP=0.35,NR=0.75,NF=0.8,
        MNP=0.5,MR=0.7,MF=0.8
    },

    [44] = {
        NP=0.97,R=0.98,F=0.985,
        NNP=1,NR=1,NF=1,
        MNP=1.025,MR=1,MF=1
    },

    [45] = {
        NP=0.97,R=0.98,F=0.985,
        NNP=1,NR=1,NF=1,
        MNP=1,MR=1,MF=1
    },

    [46] = {
        NP=0.98,R=0.985,F=0.99,
        NNP=1,NR=1,NF=1,
        MNP=1,MR=1,MF=1
    },

    [47] = {
        NP=0.98,R=0.985,F=0.99,
        NNP=1,NR=1,NF=1,
        MNP=1.05,MR=1,MF=1
    },

    [48] = {
        NP=0.985,R=0.99,F=0.995,
        NNP=1,NR=1,NF=1,
        MNP=1,MR=1,MF=1
    },

    [49] = {
        NP=0.985,R=0.99,F=0.995,
        NNP=1,NR=1,NF=1,
        MNP=1.05,MR=1,MF=1
    },

    [50] = {
        NP=0.985,R=0.99,F=0.995,
        NNP=1,NR=1,NF=1,
        MNP=1.025,MR=1,MF=1
    },

    [55] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=1,NR=0.98,NF=0.985,
        MNP=1.075,MR=1,MF=1
    },

    [66] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=1,NR=0.98,NF=0.985,
        MNP=1.125,MR=1,MF=1
    },

    [67] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=0.96,NR=0.98,NF=0.985,
        MNP=1.05,MR=1,MF=1
    },

    [68] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=0.96,NR=0.98,NF=0.985,
        MNP=1.025,MR=1,MF=1
    },

    [69] = {
        NP=0.9,R=0.95,F=0.975,
        NNP=0.96,NR=0.98,NF=0.985,
        MNP=1,MR=1,MF=1
    },

    [70] = {
        NP=0.94,R=0.96,F=0.98,
        NNP=0.97,NR=0.98,NF=0.99,
        MNP=1,MR=1,MF=1
    },

    [71] = {
        NP=0.94,R=0.96,F=0.98,
        NNP=0.97,NR=0.98,NF=0.99,
        MNP=1.025,MR=1,MF=1
    },

    [72] = {
        NP=0.94,R=0.96,F=0.98,
        NNP=0.97,NR=0.98,NF=0.99,
        MNP=1.05,MR=1,MF=1
    },

    [79] = {
        NP=0.97,R=0.98,F=0.985,
        NNP=1,NR=1,NF=1,
        MNP=1.05,MR=1,MF=1
    },

    [81] = {
        NP=0.98,R=0.985,F=0.99,
        NNP=1,NR=1,NF=1,
        MNP=1.025,MR=1,MF=1
    },

    [97] = {
        NP=0.8,R=0.9,F=0.92,
        NNP=0.95,NR=0.975,NF=0.98,
        MNP=1.025,MR=1,MF=1
    },

    [98] = {
        NP=0.8,R=0.9,F=0.92,
        NNP=0.95,NR=0.975,NF=0.98,
        MNP=1.05,MR=1,MF=1
    },

    [99] = {
        NP=0.8,R=0.9,F=0.92,
        NNP=0.95,NR=0.975,NF=0.98,
        MNP=1,MR=1,MF=1
    },

    [111] = {
        NP=0.04,R=0.5,F=0.6,
        NNP=0.125,NR=0.6,NF=0.75,
        MNP=0.33,MR=0.65,MF=0.75
    },

    [222] = {
        NP=0.02,R=0.45,F=0.55,
        NNP=0.07,NR=0.5,NF=0.65,
        MNP=0.275,MR=0.55,MF=0.65
    },

    [333] = {
        NP=0.03,R=0.5,F=0.6,
        NNP=0.1,NR=0.55,NF=0.7,
        MNP=0.3,MR=0.6,MF=0.7
    },
}

-- Category 73 coefficients verified against AMVGG's current calculator.
MULTIPLIERS[73] = {NP=0.94, R=0.96, F=0.98, NNP=1, NR=1, NF=1, MNP=1.05, MR=1, MF=1}

-- Additional coefficients from the archived AMVGG calculator (2026-10-18).
MULTIPLIERS[74] = {NP=0.94, R=0.96, F=0.98, NNP=1, NR=1, NF=1, MNP=1.025, MR=1, MF=1}
MULTIPLIERS[75] = {NP=0.94, R=0.96, F=0.98, NNP=1, NR=1, NF=1, MNP=1, MR=1, MF=1}
MULTIPLIERS[79] = {NP=0.97, R=0.98, F=0.985, NNP=1, NR=1, NF=1, MNP=1.05, MR=1, MF=1}
MULTIPLIERS[81] = {NP=0.98, R=0.985, F=0.99, NNP=1, NR=1, NF=1, MNP=1.025, MR=1, MF=1}

local EXACT_FIELD = {
    NP = "npRegularValue",
    F = "fValue",
    R = "rValue",
    FR = "regularValue",

    N = "npNeonValue",
    NF = "nfValue",
    NR = "nrValue",
    NFR = "neonValue",

    M = "npMegaValue",
    MF = "mfValue",
    MR = "mrValue",
    MFR = "megaValue",
}

-- Big.js multiplies decimal operands before rounding. Multiplying doubles
-- first loses half-way cases such as 0.00475 * 0.6 = 0.00285.
function Runtime.decimalParts(value)
    value=num(value)
    if not value or value<0 then return nil end
    local text=string.format("%.17g",value)
    for precision=1,16 do
        local candidate=string.format("%."..precision.."g",value)
        if tonumber(candidate)==value then text=candidate break end
    end
    local mantissa,exponent=text:match("^([^eE]+)[eE]([+-]?%d+)$")
    mantissa,exponent=mantissa or text,tonumber(exponent) or 0
    local point=mantissa:find(".",1,true)
    local digits=mantissa:gsub("%.",""):gsub("^0+","")
    return digits~="" and digits or "0",exponent-(point and #mantissa-point or 0)
end

function Runtime.decimalMultiplyRound(a,b,requested)
    local left,lp=Runtime.decimalParts(a)
    local right,rp=Runtime.decimalParts(b)
    if not left or not right then return nil end
    if left=="0" or right=="0" then return 0 end
    local out=table.create(#left+#right,0)
    for i=#left,1,-1 do
        local digit=tonumber(left:sub(i,i))
        for j=#right,1,-1 do out[i+j]+=digit*tonumber(right:sub(j,j)) end
    end
    for i=#out,2,-1 do
        out[i-1]+=math.floor(out[i]/10)
        out[i]%=10
    end
    local text={}
    for _,digit in ipairs(out) do text[#text+1]=tostring(digit) end
    local digits=table.concat(text):gsub("^0+","")
    local power=lp+rp
    local asNumber=tonumber(digits.."e"..tostring(power))
    if not num(asNumber) then return nil end
    -- Match AMVGG's precision selection after Big.toNumber(), while keeping
    -- the exact decimal digits for the subsequent half-up rounding.
    local places=math.min(requested or 5,asNumber~=0 and asNumber<.001 and 5 or 4)
    local keep=#digits+power+places
    if keep<0 then return 0 end
    if keep>=#digits then return asNumber end
    local retained=keep==0 and "0" or digits:sub(1,keep)
    if (tonumber(digits:sub(keep+1,keep+1)) or 0)>=5 then
        local carry=1 local chars={}
        for i=#retained,1,-1 do
            local digit=tonumber(retained:sub(i,i))+carry
            carry=math.floor(digit/10) chars[i]=tostring(digit%10)
        end
        retained=(carry>0 and "1" or "")..table.concat(chars)
    end
    return tonumber(retained.."e-"..tostring(places))
end

local function calculateCategoryVariants(category, regularValue, neonValue, megaValue)
    category = tonumber(category)
    local m = MULTIPLIERS[category]
    if not m then return nil end
    regularValue, neonValue, megaValue = num(regularValue), num(neonValue), num(megaValue)
    if not regularValue or not neonValue or not megaValue
        or regularValue < 0 or neonValue < 0 or megaValue < 0 then return nil end
    local multiply=Runtime.decimalMultiplyRound
    local regularDecimals=regularValue>=0.0175 and 3 or 5
    local special=category==11 and regularValue>.08
    return {
        NP=multiply(regularValue,special and .95 or m.NP,regularDecimals),
        R=multiply(regularValue,special and .975 or m.R,regularDecimals),
        F=multiply(regularValue,special and .975 or m.F,regularDecimals),FR=regularValue,
        N=multiply(neonValue,m.NNP),
        NR=category==11 and neonValue>.2 and neonValue or multiply(neonValue,m.NR),
        NF=category==11 and neonValue>.2 and neonValue or multiply(neonValue,m.NF),NFR=neonValue,
        M=multiply(megaValue,m.MNP),
        MR=category==11 and megaValue>.9 and megaValue or multiply(megaValue,m.MR),
        MF=category==11 and megaValue>.9 and megaValue or multiply(megaValue,m.MF),MFR=megaValue,
    }


end


local function getPetValue(entry, variant)
    if type(entry) ~= "table" then return nil, nil, false, "INVALID ENTRY" end
    if not EXACT_FIELD[variant] then return nil, nil, false, "UNKNOWN VARIANT" end
    local function exact(field)
        local value = num(entry[field])
        if value == nil or value < 0 then return nil, field, false, "MISSING/INVALID " .. field end
        return value, field, false
    end
    if entry.category == nil then
        -- This function handles real pets only. A generic value cannot
        -- identify NP/FR/Neon/Mega when the category metadata is incomplete.
        -- Keep an explicitly published matching variant; never guess one.
        local field = EXACT_FIELD[variant]
        if entry[field] ~= nil then return exact(field) end
        return nil, field, false, "NO CATEGORY / NO EXACT VARIANT PRICE"
    end
    local category = num(entry.category)
    if category == 13 then return exact(EXACT_FIELD[variant]) end
    if category == nil then return nil, nil, false, "NO CATEGORY" end
    -- Published FR/NFR/MFR values require no category coefficient. Keep
    -- them usable when AMVGG adds a category; never guess other variants.
    if variant == "FR" then return exact("regularValue") end
    if variant == "NFR" then return exact("neonValue") end
    if variant == "MFR" then return exact("megaValue") end
    if not MULTIPLIERS[category] then
        -- An unknown category cannot supply a formula. A literal matching
        -- variant is still usable; never borrow another family's price.
        local field=EXACT_FIELD[variant]
        if entry[field]~=nil then return exact(field) end
        return nil, field, false, "NO MULTIPLIER / NO EXACT VARIANT FOR CATEGORY " .. tostring(category)
    end
    -- Known coefficient categories intentionally follow AMVGG's calculator,
    -- which ignores the separate variant fields except for category 13.
    local family = variant:sub(1,1)
    local field = family == "M" and "megaValue" or (family == "N" and variant ~= "NP") and "neonValue" or "regularValue"
    local base = num(entry[field])
    if base == nil or base < 0 then return nil, field, false, "MISSING/INVALID " .. field end
    local regular = num(entry.regularValue)
    -- Unused families are not required, and never supply the requested value.
    local variants = calculateCategoryVariants(category,
        field == "regularValue" and base or math.max(0, regular or 0),
        field == "neonValue" and base or 0, field == "megaValue" and base or 0)
    local value = variants and variants[variant]
    return value, "CALC/CAT=" .. tostring(category), false, value == nil and "CALCULATED NIL" or nil
end

local function genericValue(entry)

    if type(entry) ~= "table" then
        return nil
    end

    local fields = {
        "value",
        "regularValue",
        "npRegularValue",
    }

    for _, field in ipairs(fields) do
        local value = num(entry[field])
        if value and value < 0 then value = nil end
        if value ~= nil then
            return value, field
        end
    end

    return nil
end


function Runtime.catalogPriceValid(slug, entry)
    if not Runtime.priceFieldsValid(entry) then return false end
    if slug ~= "pets" then return genericValue(entry) ~= nil end
    for variant in pairs(EXACT_FIELD) do
        if getPetValue(entry, variant) ~= nil then return true end
    end
    return false
end

--============================================================
-- ANALYZE ITEM
--============================================================

--============================================================
-- PETS-ONLY DEMAND (V11.6.2 field semantics, current AMVGG data)
-- Observed payload labels: Low=1, Medium/Decent=2, High=3.
-- Unknown formats never inherit AMVGG UI's permissive default of 2.
--============================================================
local DemandPolicy = {}
do
    local EXACT_DEMAND_FIELD = {
        NP = "npRegularDemand", F = "fDemand", R = "rDemand", FR = "regularDemand",
        N = "npNeonDemand", NF = "nfDemand", NR = "nrDemand", NFR = "neonDemand",
        M = "npMegaDemand", MF = "mfDemand", MR = "mrDemand", MFR = "megaDemand",
    }
    local LABEL_STARS = {low = 1, medium = 2, decent = 2, high = 3}

    local function getPetDemand(entry, variant)
        if entry.category == nil then return entry.demand end
        if tonumber(entry.category) == 13 then
            local field = EXACT_DEMAND_FIELD[variant]
            return field and entry[field] or nil
        end
        -- NP means regular No Potion; its N does not mean Neon.
        if variant == "NP" then return entry.regularDemand end
        if variant:find("M", 1, true) then return entry.megaDemand end
        if variant:find("N", 1, true) then return entry.neonDemand end
        return entry.regularDemand
    end

    function DemandPolicy.normalize(raw)
        return Runtime.normalizeCatalogDemand(raw)
    end

    function DemandPolicy.read(entry, source, variant)
        -- Adopt Me stores eggs in the pets inventory bucket; use AMVGG's
        -- resolved category instead. Non-pet demand is deliberately ignored.
        if source ~= "pets" then return false, nil, nil end
        local raw = getPetDemand(entry, variant)
        return true, raw, DemandPolicy.normalize(raw)
    end

    function DemandPolicy.ownAnalysisReason(analysis)
        if analysis and analysis.isRealPet then
            if analysis.demandStars == nil then return "DEMAND UNKNOWN" end
        end
        return nil
    end

    function DemandPolicy.hasOwnThreeStar(result)
        for _, row in ipairs(result.items or {}) do
            if row.isRealPet and row.demandStars == 3 then return true end
        end
        return false
    end

    function DemandPolicy.credit(rawValue, analysis, itemMinimumWinPercent, ownThreeStar)
        -- This profile applies only if a real 3-star pet is in OUR final offer.
        -- Each counted incoming item keeps its own required margin. These
        -- credits are added before comparing against our complete raw value.
        if ownThreeStar then
            if analysis and analysis.isRealPet then
                local stars = analysis.demandStars
                if stars == 3 then return rawValue / 1.1485, "OUR3/3STAR", 15 end
                if stars == 2 then return rawValue / 1.1985, "OUR3/2STAR", 20 end
                if stars == 1 then return rawValue / 1.2485, "OUR3/1STAR", 25 end
                return nil, "DEMAND UNKNOWN"
            end
            return rawValue / 1.1985, "OUR3/ITEM", 20
        end
        if analysis and analysis.royalFairytaleEgg then return rawValue / 1.15, "ITEM" end
        if analysis and analysis.isRealPet then
            local stars = analysis.demandStars
            if stars == 3 then return rawValue / 1.0985, "3STAR" end
            if stars == 2 then return rawValue / 1.1485, "2STAR" end
            if stars == 1 then return rawValue / 1.1985, "1STAR" end
            return nil, "DEMAND UNKNOWN"
        end
        return rawValue / (1 + itemMinimumWinPercent / 100), "ITEM"
    end

    function DemandPolicy.offerCredit(result, ownThreeStar, itemMinimumWinPercent)
        local total = 0
        for _, row in ipairs(result.items or {}) do
            -- Never restore value to filtered eggs, listed no-potion pets,
            -- below-minimum incoming items, unknown prices or new items.
            if row.effectiveValue > 0 then
                local credit = DemandPolicy.credit(row.data.value, row.data.analysis,
                    itemMinimumWinPercent, ownThreeStar)
                if num(credit) == nil or credit < 0 or num(total + credit) == nil then return nil end
                total += credit
            end
        end
        return total
    end
end

function Runtime.categoryPriceReady(slug)
    if not AMVGG.ready or AMVGG.dataStale then return false end
    local state=AMVGG.categoryState and AMVGG.categoryState[slug]
    if AMVGG.categoryState and (not state or state.ready~=true or state.stale==true) then return false end
    local checked
    if state then checked=num(state.checkedAt) else checked=num(Runtime.lastRefreshClock) end
    if not checked then return false end
    local age=os.clock()-checked
    -- A verified snapshot remains usable throughout an ordinary refresh.
    -- A stalled worker can never make that snapshot valid indefinitely.
    local interval=Runtime.priceRefreshInterval and Runtime.priceRefreshInterval() or 300
    return age>=0 and age<=interval+150
end


function Runtime.offerPriceCategories(mine, theirs)
    local slugs = {}
    for side, offer in ipairs({mine or {}, theirs or {}}) do
        local raw = type(offer.items) == "table" and offer.items
            or type(offer.offer_items) == "table" and offer.offer_items or {}
        for _, rawItem in pairs(raw) do
            -- Resolve identity just as getOfferItems() does for valuation.
            -- Do not modify the original ClientData item.
            local item = Runtime.resolveItem(rawItem)
            -- A permanently excluded item needs no price to be ignored on
            -- their side or removed from ours. All other own items need prices.
            if Runtime.isExcludedTradeItem(item)
                or (side == 2 and Runtime.incomingItemIgnoreReason(item)) then continue end
            local entry, slug = findAMVGG(item)
            if entry and slug then slugs[slug] = true end
        end
    end
    return slugs
end

function Runtime.offerPricesReady(mine, theirs)
    if not AMVGG.ready or AMVGG.dataStale then return false end
    for slug in pairs(Runtime.offerPriceCategories(mine, theirs)) do
        if not Runtime.categoryPriceReady(slug) then return false end
    end
    return true
end

function Runtime.offerPriceSignature(mine, theirs)
    if not AMVGG.categoryState then return tostring(AMVGG.version) end
    local slugs = Runtime.offerPriceCategories(mine, theirs)
    local keys = {} for slug in pairs(slugs) do keys[#keys+1] = slug end table.sort(keys)
    local result = {}
    for _, slug in ipairs(keys) do result[#result+1] = slug..":"..tostring((AMVGG.categoryState[slug] or {}).version or 0) end
    return table.concat(result, "|")
end

local function analyzeItem(item)
    item = Runtime.resolveItem(item)

    local result = {

        name =
            getItemName(
                item
            ),

        category =
            getCategoryDisplay(
                item
            ),

        variant =
            getVariant(
                item
            ),

        source =
            nil,

        isRealPet = false,
        rawDemand = nil,
        demandStars = nil,

        value =
            nil,

        field =
            nil,

        estimated =
            false,

        reason =
            nil,
    }

    if not AMVGG.ready then

        result.reason =
            "AMVGG NOT READY"

        return result
    end

    local entry,
        source =
        findAMVGG(
            item
        )

    if not entry then

        result.reason =
            (type(item) == "table" and item.__amIdentityReason) or "NOT FOUND"

        return result
    end

    if not Runtime.categoryPriceReady(source) then
        result.source, result.reason = source, "CATALOG UPDATE FAILED: " .. tostring(source)
        return result
    end

    result.royalFairytaleEgg = source == "eggs" and normalize(entry.name) == normalize("Royal Fairytale Egg")
    result.entry = entry
    result.source =
        source

    if source == "pets" and result.variant == "UNKNOWN" then
        result.isRealPet = true
        result.reason = select(2, getVariant(item)) or "PET VARIANT UNKNOWN"
        return result
    end
    result.isRealPet, result.rawDemand, result.demandStars =
        DemandPolicy.read(entry, source, result.variant)

    if source == "pets" then

        local value,
            field,
            estimated,
            valueReason =
            getPetValue(
                entry,
                result.variant
            )

        result.value =
            value

        result.field =
            field

        -- Values calculated by the V11.6.2 engine mirror AMVGG calculator
        -- logic and are therefore not marked as guessed EST values.
        result.estimated =
            estimated == true

        if value == nil then
            result.reason =
                valueReason
                or "NO VALUE"
        elseif estimated then
            result.reason = "ESTIMATED"
        end

        return result
    end

    result.variant =
        ""

    local value,
        field =
        genericValue(
            entry
        )

    result.value =
        value

    result.field =
        field

    if value == nil then
        result.reason = "NO VALUE"
    end

    return result
end


--============================================================
-- SETTINGS
--============================================================

function DemandPolicy.ownItemReason(item)
    return DemandPolicy.ownAnalysisReason(analyzeItem(item))
end

Runtime.numberLimits = {
                        minProfitPercent={0,500}, itemMinimumWinPercent={0,500},
                        myMinItemValue={0.0005,1000000}, theirMinItemValue={0.0005,1000000}, allMinItemValue={0.0005,1000000},
                        maxOurItems={1,18}, optimizerBeam={80,2000}, newItemHours={0,720}, refreshMinutes={1,1440},
                        requestTimeout={1,300}, firstItemTimeout={5,3600}, addTimeout={5,3600}, unknownBlockTimeout={5,3600},
                        playerCooldown={0,86400}, settleSeconds={0,60}, partnerRebuildDelay={0,120}, maxTradeSeconds={180,7200},
                        showcaseDelay={0,120}, itemActionDelay={0.1,10}, postRebuildDelay={0.25,30}, preAcceptDelay={0,120},
                        secondConfirmDelay={0,120}, plazaHopMinutes={0,1440},
                        waitWindowProfile={0,1}, askAddWindowProfile={0,1}, plazaHopProfile={0,1},
                    }

function Runtime.numberValue(key,value,fallbackMin,fallbackMax)
    local parsed=num(value)
    if not parsed then return nil end
    local bounds=Runtime.numberLimits[key] or {fallbackMin or 0,fallbackMax or 1000000}
    parsed=math.clamp(parsed,bounds[1],bounds[2])
    if key=="maxOurItems" or key=="optimizerBeam" then parsed=math.floor(parsed) end
    return parsed
end

local SETTINGS_FILE =
    "am_trade_device_v1170.json"

local FIRST_SEEN_FILE =
    "am_first_seen_v1170_" .. tostring(LocalPlayer.UserId) .. ".json"


local Settings = {

    autoTrade =
        false,

    minProfitPercent =
        10,

    -- Applies only to counted incoming non-pet items; pet rules are fixed.
    itemMinimumWinPercent =
        15,

    -- Minimum-value filter mode:
    -- ALL      -> ALL MIN ITEM VALUE applies to both sides.
    -- SEPARATE -> MY and THEIR thresholds are independent.
    minValueMode =
        "ALL",

    myMinItemValue =
        0.0005,

    theirMinItemValue =
        0.0005,

    allMinItemValue =
        0.0005,

    requestTimeout =
        15,

    -- Full wait AFTER our first showcase item is actually sent.
    firstItemTimeout =
        50,

    -- Fresh wait after ASK ADD. If THEIR offer does not change for this
    -- entire window, decline. Any real partner add/remove starts a fresh window.
    addTimeout =
        100,

    -- BLOCK UNKNOWN wait window. If an UNKNOWN item remains unchanged for
    -- this many seconds, decline. Any partner offer change starts a fresh wait.
    unknownBlockTimeout =
        65,

    -- One-time migration marker for the new 100-second ASK ADD window.
    askAddWindowProfile =
        0,

    playerCooldown =
        300,

    settleSeconds =
        2,

    -- Debounce THEIR side. Every partner add/remove resets this timer.
    -- We do not rebuild our offer until their side has been unchanged
    -- for the full delay, so 1-2 quick items do not trigger an instant rebuild.
    partnerRebuildDelay =
        10,

    -- Long enough that repeated 70-second add windows are not cut off early.
    maxTradeSeconds =
        600,

    newItemHours =
        24,

    refreshMinutes =
        5,

    allowedItems =
        "",

    chatRequests =
        true,

    maxOurItems =
        18,

    optimizerBeam =
        350,

    -- Wait before exposing our highest safe showcase item at trade start.
    showcaseDelay =
        5,

    -- Migration marker so old saved 25/40 timing values become 50/70 once.
    waitWindowProfile =
        0,

    -- Delay between every add/remove action in our offer.
    -- This prevents the bot from dumping many units into the trade at once.
    itemActionDelay =
        0.85,

    -- Extra wait after the chosen offer has been fully rebuilt.
    postRebuildDelay =
        1.25,

    -- Countdown after the final offer is stable before FIRST ACCEPT.
    preAcceptDelay =
        4,

    -- After observing the confirmation stage, wait this long before CONFIRM.
    -- Adopt Me's confirmation transition can take different amounts of time
    -- depending on the amount of units in the trade, so never confirm instantly.
    secondConfirmDelay =
        10,

    -- Server router / hopper.
    -- If we are in a normal Adopt Me server, route to Trading Plaza.
    -- If already in Trading Plaza, move to another public Plaza server
    -- after this many minutes.
    plazaAutoRoute =
        true,

    plazaHopMinutes =
        15,

    -- One-time migration marker: move the old default 20-minute hop to 15.
    plazaHopProfile =
        0,

    -- Many low/mid pets on AMVGG do not expose an exact NP/R/F field and
    -- fall back to our variant estimate. Allow those estimates only for
    -- OUR pets so the optimizer can actually use pets. Incoming estimated
    -- values can still be blocked by BLOCK ESTIMATED VALUES.
    allowEstimatedOwnPets =
        true,

    blockEstimated =
        true,

    -- Only listed incoming pets without Fly/Ride are excluded.
    -- All unlisted pets, including plain Neon/Mega, count normally.
    excludeUnwantedIncomingNoPotion =
        true,
}


-- Fresh categories use their own last verification, failed categories retry
-- independently. Loading a candidate does not invalidate a published snapshot.
function Runtime.priceRefreshInterval()
    return Runtime.numberValue("refreshMinutes",Settings.refreshMinutes,1,1440)*60
end
function Runtime.categoryRefreshAt(slug)
    local state=(AMVGG.categoryState or {})[slug]
    if not state then return 0 end
    if state.ready~=true or state.stale==true then return num(state.nextAttemptAt) or num(Runtime.priceRetryAt) or 0 end
    return (num(state.checkedAt) or num(Runtime.lastRefreshClock) or 0)+Runtime.priceRefreshInterval()
end
function Runtime.nextPriceRefreshAt(names)
    names=names or Runtime.priceCatalogNames
    if type(names)~="table" then
        if AMVGG.partialStale or AMVGG.dataStale or not AMVGG.ready then return num(Runtime.priceRetryAt) or 0 end
        return (num(Runtime.lastRefreshClock) or 0)+Runtime.priceRefreshInterval()
    end
    local due=math.huge
    for _,slug in ipairs(names) do due=math.min(due,Runtime.categoryRefreshAt(slug)) end
    return math.max(due,num(Runtime.priceCycleRetryAt) or 0)
end

local function loadJSON(path)
    return Runtime.readSavedJSON(path)
end

Runtime.fileSchemas = Runtime.fileSchemas or {}
Runtime.fileReadBlocked = Runtime.fileReadBlocked or {}
Runtime.fileLastGood = Runtime.fileLastGood or {}
Runtime.fileObserved = Runtime.fileObserved or {}
Runtime.storageErrorKinds = Runtime.storageErrorKinds or {}
Runtime.legacyFiles = {[SETTINGS_FILE]="am_trade_v1170.json", [FIRST_SEEN_FILE]="am_first_seen_v1170.json"}
Runtime.settingsDefaults = shallowCopy(Settings)
Runtime.settingsLocalOverrides = {}
Runtime.settingsObserved = shallowCopy(Settings)
Runtime.settingsUI = {}
function Runtime.settingsPolicyComplete(data)
    if type(data) ~= "table" then return false end
    -- Snapshots from previous versions remain compatible when all trade
    -- permissions are present. Missing fields must not mean unrestricted ON.
    local keys = {"autoTrade", "allowedItems", "minValueMode", "allMinItemValue", "myMinItemValue", "theirMinItemValue",
        "itemMinimumWinPercent", "newItemHours", "blockEstimated", "allowEstimatedOwnPets",
        "excludeUnwantedIncomingNoPotion", "minProfitPercent", "maxOurItems"}
    for _, key in ipairs(keys) do
        local value, default = data[key], Runtime.settingsDefaults[key]
        if value == nil then return false end
        if type(default) == "number" then
            if num(value) == nil then return false end
        elseif type(default) == "boolean" then
            if type(value) ~= "boolean" and value ~= "true" and value ~= "false" then return false end
        elseif type(value) ~= type(default) then return false end
    end
    local mode = data.minValueMode:upper()
    return mode == "ALL" or mode == "SEPARATE"
end

function Runtime.settingsOwnerMatches(data)
    local owner=type(data)=="table" and data.ownerUserId
    return (type(owner)=="string" or type(owner)=="number") and num(owner)==LocalPlayer.UserId
end

Runtime.fileSchemas[SETTINGS_FILE] = function(data)
    -- The user explicitly shares this complete local policy across accounts.
    -- Personal ownership is checked only while importing a personal old file.
    if data.settingsScope~=nil and data.settingsScope~="device" then return false end
    if (data.autoTrade == true or data.autoTrade == "true")
        and not Runtime.settingsPolicyComplete(data) then return false end
    local known = 0
    for key, value in pairs(data) do
        local default = Runtime.settingsDefaults[key]
        if default ~= nil then
            known += 1
            if type(default) == "number" then
                if num(value) == nil then return false end
            elseif type(default) == "boolean" then
                if type(value) ~= "boolean" and value ~= "true" and value ~= "false" then return false end
            elseif type(value) ~= type(default) then return false end
        end
    end
    return known > 0
end

-- One local executor workspace is one device settings scope. No settings are
-- uploaded or fetched over HTTP. Account history and teleport state stay separate.
Runtime.settingsFile = SETTINGS_FILE
Runtime.personalSettingsFile = "am_trade_v1170_" .. tostring(LocalPlayer.UserId) .. ".json"
Runtime.settingsScope = "DEVICE / LOCAL WORKSPACE"

function Runtime.readDeviceSettingsLegacy()
    local function read(path, personal)
        if not isfile(path) then return nil, "MISSING" end
        local data = HttpService:JSONDecode(readfile(path))
        if not Runtime.savedJSONValid(SETTINGS_FILE, data) then error("INVALID LEGACY SETTINGS") end
        if personal and data.ownerUserId ~= nil and not Runtime.settingsOwnerMatches(data) then
            error("PERSONAL SETTINGS OWNER MISMATCH")
        end
        return data, "READ"
    end
    for _, candidate in ipairs({{Runtime.personalSettingsFile, true}, {"am_trade_v1170.json", false}}) do
        local name, personal = candidate[1], candidate[2]
        local ok, data, status = pcall(read, name, personal)
        local backupOK, backup, backupStatus = pcall(read, name .. ".bak", personal)
        local stageOK, stage, stageStatus = pcall(read, name .. ".tmp", personal)
        local origin
        if ok and status == "READ" then origin = "LEGACY"
        elseif backupOK and backupStatus == "READ" then data, origin = table.clone(backup), "LEGACY_BACKUP"
        elseif stageOK and stageStatus == "READ" then data, origin = table.clone(stage), "STAGING"
        elseif ok and status == "MISSING" and backupOK and backupStatus == "MISSING" and stageOK and stageStatus == "MISSING" then
            data = nil
        else return nil, "ERROR", "LEGACY SETTINGS UNREADABLE: " .. name end
        if data then
            if origin ~= "LEGACY" then data = table.clone(data) data.autoTrade = false end
            if stageOK and stageStatus == "READ" and (stage.autoTrade == false or stage.autoTrade == "false") then
                data = table.clone(data) data.autoTrade = false origin = "OFF_STAGE"
            end
            Runtime.settingsMigrationNotice = "LOCAL DEVICE PROFILE: imported " .. name
            return data, "READ", origin
        end
    end
    return nil, "MISSING"
end

function Runtime.settingsValuesEqual(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for key in pairs(Runtime.settingsDefaults) do if a[key] ~= b[key] then return false end end
    return true
end

function Runtime.deviceSettingsChanges(origin)
    local pending = Runtime.pendingSettings()
    local changed = shallowCopy(pending and pending.changes or {})
    for key in pairs(Runtime.settingsLocalOverrides) do changed[key]=true end
    local baseline = origin == "boot" and Runtime.settingsBootSnapshot or Runtime.settingsObserved
    for key, value in pairs(Settings) do
        if Runtime.settingsDefaults[key] ~= nil and (not baseline or value ~= baseline[key]) then changed[key] = true end
    end
    return changed
end



function Runtime.storageIssue(path, message, kind)
    Runtime.storageErrors = Runtime.storageErrors or {}
    Runtime.storageErrorKinds = Runtime.storageErrorKinds or {}
    local errors = Runtime.storageErrorKinds[path] or {}
    Runtime.storageErrorKinds[path] = errors
    errors[kind or "general"] = message
    local messages = {}
    for _, key in ipairs({"read", "write", "general", "recovery", "maintenance"}) do
        if errors[key] then messages[#messages+1] = errors[key] end
    end
    local combined = #messages > 0 and table.concat(messages, " | ") or nil
    if combined and Runtime.storageErrors[path] ~= combined then
        warn("[AM STORAGE] " .. tostring(path) .. ": " .. combined)
    end
    Runtime.storageErrors[path] = combined
end

function Runtime.savedJSONValid(path, data)
    if type(data) ~= "table" then return false end
    local validator = Runtime.fileSchemas[path]
    return not validator or validator(data) == true
end

function Runtime.readSavedJSON(path, forCommit)
    local function read(candidate)
        if type(isfile) ~= "function" or type(readfile) ~= "function" then error("FILE API UNAVAILABLE") end
        if not isfile(candidate) then return nil, "MISSING" end
        if candidate==path or candidate==path..".bak" or candidate==path..".tmp" then Runtime.fileObserved[path]=true end
        local text = readfile(candidate)
        local data = HttpService:JSONDecode(text)
        if not Runtime.savedJSONValid(path, data) then error("INVALID SAVED JSON SCHEMA") end
        return data, "READ", text
    end
    local ok, data, status, text = pcall(read, path)
    if ok and status == "READ" then
        if path == SETTINGS_FILE and not forCommit then
            local stageOK, stage, stageStatus = pcall(read, path .. ".tmp")
            if stageOK and stageStatus == "READ" and (stage.autoTrade == false or stage.autoTrade == "false")
                and (data.autoTrade == true or data.autoTrade == "true") then
                data = table.clone(data)
                data.autoTrade = false
                local encodedOK,safeText=pcall(HttpService.JSONEncode,HttpService,data)
                if not encodedOK then return nil,"ERROR" end
                Runtime.fileLastGood[path],Runtime.fileReadBlocked[path]=safeText,nil
                Runtime.storageIssue(path,"PENDING VERIFIED OFF; MAIN NEEDS REPAIR","read")
                return data, "READ", "OFF_STAGE"
            end
        end
        Runtime.fileLastGood[path], Runtime.fileReadBlocked[path] = text, nil
        Runtime.storageIssue(path, nil, "read")
        return data, "READ"
    end
    local backupOK, backup, backupStatus, backupText = pcall(read, path .. ".bak")
    if backupOK and backupStatus == "READ" then
        if path==SETTINGS_FILE and not forCommit then
            local stageOK,stage,stageStatus=pcall(read,path..".tmp")
            if stageOK and stageStatus=="READ" and (stage.autoTrade==false or stage.autoTrade=="false")
                and (backup.autoTrade==true or backup.autoTrade=="true") then
                backup=table.clone(backup) backup.autoTrade=false
                local encodedOK,safeText=pcall(HttpService.JSONEncode,HttpService,backup)
                if not encodedOK then return nil,"ERROR" end
                Runtime.fileLastGood[path],Runtime.fileReadBlocked[path]=safeText,nil
                Runtime.storageIssue(path,"PENDING VERIFIED OFF; MAIN NEEDS REPAIR","read")
                return backup,"READ","OFF_STAGE"
            end
        end
        -- The backup may predate a more restrictive damaged main file.
        -- Recover its settings, but never its permission to start trading.
        if path == SETTINGS_FILE and not forCommit then
            backup = table.clone(backup)
            backup.autoTrade = false
            local encodedOK, safeText = pcall(HttpService.JSONEncode, HttpService, backup)
            if not encodedOK then return nil, "ERROR" end
            backupText = safeText
        end
        Runtime.fileLastGood[path], Runtime.fileReadBlocked[path] = backupText, nil
        Runtime.storageIssue(path, "RECOVERED VERIFIED BACKUP; MAIN FILE NEEDS REPAIR", "read")
        return backup, "READ", "BACKUP"
    end
    -- Recover the first verified history even if committing main failed.
    -- A stage is never preferred to an existing trusted committed history.
    if path == FIRST_SEEN_FILE or path == SETTINGS_FILE then
        local stageOK, stage, stageStatus, stageText = pcall(read, path .. ".tmp")
        if stageOK and stageStatus == "READ" and (path == SETTINGS_FILE or stage.initialized == true) then
            if path == SETTINGS_FILE then
                stage = table.clone(stage)
                stage.autoTrade = false -- An interrupted first commit cannot restart trading.
                local encodedOK, safeText = pcall(HttpService.JSONEncode, HttpService, stage)
                if not encodedOK or type(safeText) ~= "string" then
                    Runtime.fileReadBlocked[path] = true
                    Runtime.storageIssue(path, "SETTINGS RECOVERY ENCODING FAILED", "read")
                    return nil, "ERROR"
                end
                stageText = safeText -- Backup must preserve recovered OFF, not the original ON.
            end
            Runtime.fileLastGood[path], Runtime.fileReadBlocked[path] = stageText, nil
            Runtime.storageIssue(path, path == SETTINGS_FILE and "RECOVERED SETTINGS STAGING; AUTO TRADE OFF; MAIN FILE NEEDS REPAIR" or "RECOVERED HISTORY STAGING; MAIN FILE NEEDS REPAIR", "read")
            return stage, "READ", "STAGING"
        end
        if not stageOK or stageStatus ~= "MISSING" then ok, data, status = false, stage, "ERROR" end
    end
    if ok and status == "MISSING" and backupOK and backupStatus == "MISSING" then
        if path==SETTINGS_FILE then
            local migrated,migrationStatus,origin=Runtime.readDeviceSettingsLegacy()
            if migrationStatus=="READ" then
                Runtime.fileLastGood[path]=HttpService:JSONEncode(migrated)
                Runtime.fileReadBlocked[path]=nil
                Runtime.storageIssue(path,nil,"read")
                return migrated,"READ",origin
            elseif migrationStatus=="ERROR" then
                Runtime.fileReadBlocked[path]=true
                Runtime.storageIssue(path,origin,"read")
                return nil,"ERROR",origin
            end
        end
        local legacy = path~=SETTINGS_FILE and Runtime.legacyFiles[path] or nil
        if legacy and legacy ~= path then
            local legacyOK,legacyData,legacyStatus,legacyText=pcall(read,legacy)
            local backupOK,backupData,backupStatus,backupText=pcall(read,legacy .. ".bak")
            local mainAllowed=legacyOK and legacyStatus=="READ"
                and (path~=SETTINGS_FILE or Runtime.settingsOwnerMatches(legacyData))
            local backupAllowed=backupOK and backupStatus=="READ"
                and (path~=SETTINGS_FILE or Runtime.settingsOwnerMatches(backupData))
            if mainAllowed or backupAllowed then
                local recoveredBackup=not mainAllowed
                if recoveredBackup then
                    legacyData,legacyText=backupData,backupText
                    if path==SETTINGS_FILE then
                        legacyData=table.clone(legacyData) legacyData.autoTrade=false
                        local encodedOK,safeText=pcall(HttpService.JSONEncode,HttpService,legacyData)
                        if not encodedOK then return nil,"ERROR" end
                        legacyText=safeText
                    end
                end
                Runtime.fileLastGood[path],Runtime.fileReadBlocked[path]=legacyText,nil
                Runtime.storageIssue(path,nil,"read")
                return legacyData,"READ",recoveredBackup and "LEGACY_BACKUP" or "LEGACY"
            end
            if path==SETTINGS_FILE then
                -- A shared legacy file cannot establish permission for this
                -- account. Import none of its policy, including its allowlist.
                if legacyStatus~="MISSING" or backupStatus~="MISSING" then
                    Runtime.settingsMigrationNotice="SHARED SETTINGS SKIPPED: OWNER NOT VERIFIED; AUTO TRADE OFF"
                end
            elseif not legacyOK or not backupOK then
                ok,data,status=false,not legacyOK and legacyData or backupData,"ERROR"
            end
        end

        if ok and not Runtime.fileObserved[path] and Runtime.fileLastGood[path]==nil then
            Runtime.fileReadBlocked[path]=nil
            Runtime.fileLastGood[path] = nil
            Runtime.storageIssue(path, nil, "read")
            return nil, "MISSING"
        end
    end
    local message = "READ FAILED: " .. tostring(not ok and data or not backupOK and backup or "TRUSTED FILE UNAVAILABLE"):sub(1,140)
    Runtime.fileReadBlocked[path] = true
    Runtime.storageIssue(path, message, "read")
    return nil, "ERROR", message
end

function Runtime.registerSettingsUI(refresh)
    Runtime.settingsUI[#Runtime.settingsUI+1] = refresh
end
function Runtime.refreshSettingsUI()
    for _, refresh in ipairs(Runtime.settingsUI or {}) do
        local ok, err = pcall(refresh)
        if not ok then warn("[AM SETTINGS UI] " .. tostring(err)) end
    end
end
function Runtime.captureSettingsEdits()
    for key, value in pairs(Settings) do
        if value ~= Runtime.settingsObserved[key] then Runtime.settingsLocalOverrides[key] = value end
    end
end
function Runtime.settingsBaseline()
    Runtime.settingsObserved = shallowCopy(Settings)
end

function Runtime.storageNotice()
    local errors = {}
    for path, message in pairs(Runtime.storageErrors or {}) do
        errors[#errors + 1] = tostring(path) .. ": " .. tostring(message)
    end
    table.sort(errors)
    return #errors > 0 and ("STORAGE ERROR • " .. table.concat(errors, " | ")) or nil
end

-- Writer ownership survives coroutine cancellation without a timeout lease.
-- A live suspended writer keeps its lock; dead writers are reclaimed safely.
function Runtime.releaseFileWriters()
    local writers = ENV.__AM_ANALYZER_FILE_WRITERS
    if type(writers) ~= "table" then return end
    for path, owner in pairs(writers) do
        if type(owner) == "table" and owner.runtime == Runtime then
            local thread = owner.thread
            if type(thread) == "thread" and thread ~= coroutine.running() and coroutine.status(thread) ~= "dead" then
                local cancel = Runtime.nativeTask and Runtime.nativeTask.cancel
                if type(cancel) == "function" then pcall(cancel, thread) end
            end
            if type(thread) == "thread" and coroutine.status(thread) == "dead" and writers[path] == owner then
                writers[path] = nil
            end
        end
    end
end

function Runtime.fileWriteAllowed()
    return Runtime.alive() or (Runtime.stopping == true
        and Runtime.shutdownWriter == coroutine.running() and ENV.__AM_ANALYZER_RUNTIME == Runtime)
end

-- All public storage entry points use this bound, including synchronous callers
-- in the trade controller. A cancelled writer must be dead before replacement.
function Runtime.runStorageBounded(fn)
    if not Runtime.fileWriteAllowed() then return false,"STORAGE OPERATION CANCELLED" end
    local shutdown=Runtime.stopping==true and Runtime.shutdownWriter==coroutine.running()
    local previous=Runtime.shutdownWriter
    local function current()
        if shutdown then return Runtime.stopping==true and ENV.__AM_ANALYZER_RUNTIME==Runtime end
        return Runtime.alive()
    end
    local result=table.pack(Runtime.runBounded(function()
        if shutdown then Runtime.shutdownWriter=coroutine.running() end
        return fn()
    end,8,current,shutdown))
    if shutdown then Runtime.shutdownWriter=previous end
    return table.unpack(result,1,result.n)
end

function Runtime.storageWriterActive(kind)
    local key=kind.."Writer"
    local writer=Runtime[key]
    if type(writer)=="thread" and coroutine.status(writer)~="dead" then
        local deadline=num(Runtime[key.."Deadline"])
        if deadline and os.clock()>=deadline and writer~=coroutine.running() then Runtime.cancelBounded(writer) end
        if coroutine.status(writer)~="dead" then return true end
    end
    Runtime[key],Runtime[key.."Deadline"]=nil,nil
    return false
end


local function saveJSON(path, data, expectedMain)
    if path==SETTINGS_FILE then return false,"SETTINGS REQUIRE IMMUTABLE JOURNAL" end
    if not Runtime.fileWriteAllowed() then return false, "STORAGE WRITE CANCELLED" end
    ENV.__AM_ANALYZER_FILE_WRITERS = ENV.__AM_ANALYZER_FILE_WRITERS or {}
    local writers = ENV.__AM_ANALYZER_FILE_WRITERS
    local previousOwner = writers[path]
    if previousOwner then
        -- Pre-V48 owners had no thread metadata. The previous analyzer is
        -- stopped at boot; its legacy orphan cannot represent a V48 writer.
        local thread = type(previousOwner) == "table" and previousOwner.thread
        if type(thread) ~= "thread" or coroutine.status(thread) == "dead" then
            if writers[path] == previousOwner then writers[path] = nil end
        else
            return false, "STORAGE WRITE BUSY"
        end
    end
    local owner = {runtime=Runtime, thread=coroutine.running()}
    writers[path] = owner
    local function checked(call, ...)
        if not Runtime.fileWriteAllowed() or writers[path] ~= owner then error("STORAGE WRITE CANCELLED", 0) end
        local result = table.pack(call(...))
        if not Runtime.fileWriteAllowed() or writers[path] ~= owner then error("STORAGE WRITE CANCELLED", 0) end
        return table.unpack(result, 1, result.n)
    end
    local function save()
        local _, status = checked(Runtime.readSavedJSON, path, true)
        if status == "ERROR" then return false, Runtime.storageErrors[path] end
        if not Runtime.savedJSONValid(path, data) then return false, "INVALID SAVE SCHEMA" end
        local previous = Runtime.fileLastGood[path]
        local initialMain = checked(isfile, path) and checked(readfile, path) or nil
        if expectedMain~=nil then
            local expected=expectedMain
            if expected==false then expected=nil end
            if initialMain~=expected then return false,"STORAGE WRITE CONFLICT" end
        end
        if type(writefile) ~= "function" then error("WRITEFILE UNAVAILABLE") end
        local snapshot=data
        local encoded = checked(HttpService.JSONEncode, HttpService, snapshot)
        if type(encoded) ~= "string" then error("JSON ENCODING FAILED") end
        local function verify(candidate, wanted)
            local actual = checked(readfile, candidate)
            if actual ~= wanted or not Runtime.savedJSONValid(path,checked(HttpService.JSONDecode,HttpService,actual)) then
                error("WRITE VERIFICATION FAILED")
            end
        end
        local function mainUnchanged()
            return (checked(isfile,path) and checked(readfile,path) or nil) == initialMain
        end
        checked(writefile,path .. ".tmp",encoded)
        verify(path .. ".tmp",encoded)
        if not mainUnchanged() then return false, "STORAGE WRITE CONFLICT" end
        if previous ~= nil then
            local backupOK, backup = pcall(checked,readfile,path .. ".bak")
            if not backupOK or backup ~= previous then checked(writefile,path .. ".bak",previous) end
            verify(path .. ".bak",previous)
        end
        if not mainUnchanged() then return false, "STORAGE WRITE CONFLICT" end
        checked(writefile,path,encoded)
        verify(path,encoded)
        Runtime.fileLastGood[path] = encoded
        return true
    end
    local called, ok, err = pcall(save)
    if writers[path] == owner then writers[path] = nil end
    if not called then err,ok=ok,false end
    local message = not ok and tostring(err or "SAVE FAILED"):sub(1,180) or nil
    if Runtime.alive() then
        Runtime.storageIssue(path,message,"write")
        if ok then Runtime.storageIssue(path,nil,"read") end
    end
    return ok,message
end

-- Immutable full snapshots carry a separate version for each setting. A
-- snapshot may delete only older files whose every field it already covers.
Runtime.settingsJournalPrefix="am_trade_device_v1171_state_"
Runtime.settingsJournalMarker="am_trade_device_v1170_journal.flag"
Runtime.settingsJournalReadLegacy=Runtime.readSavedJSON
Runtime.settingsJournalClock=0
Runtime.settingsJournalCache={}
Runtime.settingsJournalSeen={}
Runtime.settingsDamaged={}
Runtime.settingsJournalRecoveries={}

function Runtime.newDeviceRecordID()
    local id=HttpService:GenerateGUID(false):gsub("%-",""):lower()
    assert(#id==32 and id:match("^[a-f0-9]+$"),"INVALID SETTINGS RECORD ID")
    return id
end

function Runtime.nextDeviceRecordClock()
    local wall=os.time()*1000
    if DateTime and type(DateTime.now)=="function" then
        local ok,value=pcall(function() return DateTime.now().UnixTimestampMillis end)
        if ok and num(value) then wall=value end
    end
    Runtime.settingsJournalClock=math.max(wall,Runtime.settingsJournalClock or 0)+1
    return Runtime.settingsJournalClock
end

function Runtime.copyApproval(source)
    local out={}
    for key,value in pairs(source or {}) do if value==true then out[key]=true end end
    return out
end

function Runtime.settingValue(key,value)
    local default=Runtime.settingsDefaults[key]
    if type(default)=="number" then return Runtime.numberValue(key,value) end
    if type(default)=="boolean" then
        if value==true or value=="true" then return true end
        if value==false or value=="false" then return false end
        return nil
    end
    if type(default)=="string" and type(value)=="string" then return value end
end

function Runtime.deviceFieldWins(a,b,key)
    if not b then return true end
    if a.clock~=b.clock then return a.clock>b.clock end
    if a.clock==0 then return a.id<b.id end
    if key=="autoTrade" and a.value~=b.value then return a.value==false end
    return a.id>b.id
end

function Runtime.deviceSeedFields(data,id)
    local out={}
    for key,default in pairs(Runtime.settingsDefaults) do
        local value=Runtime.settingValue(key,data and data[key])
        out[key]={value=value~=nil and value or default,clock=0,id=id,approval={}}
        -- false must not fall through Lua's and/or expression.
        if value==false then out[key].value=false end
    end
    return out
end

function Runtime.deviceStateValid(record,id)
    if type(record)~="table" or record.format~=71 or record.id~=id or type(record.fields)~="table"
        or type(record.clock)~="number" or not num(record.clock) or record.clock<1 or record.clock>1e15 or record.clock%1~=0
        or type(record.recoveries)~="table" then return false end
    for token,value in pairs(record.recoveries) do
        if type(token)~="string" or #token>240 or value~=true then return false end
    end
    for key in pairs(Runtime.settingsDefaults) do
        local field=record.fields[key]
        if type(field)~="table" or Runtime.settingValue(key,field.value)~=field.value or field.value==nil
            or type(field.clock)~="number" or not num(field.clock) or field.clock<0 or field.clock>record.clock or field.clock%1~=0
            or type(field.id)~="string" or #field.id~=32 or not field.id:match("^[a-f0-9]+$")
            or type(field.approval)~="table" then return false end
        for token,value in pairs(field.approval) do
            if type(token)~="string" or #token>240 or value~=true then return false end
        end
    end
    return true
end

function Runtime.convertDeviceEvent(record,id)
    if type(record)~="table" or record.format~=70 or record.id~=id or type(record.clock)~="number" or not num(record.clock)
        or record.clock<1 or record.clock>1e15 or record.clock%1~=0 or type(record.patch)~="table"
        or type(record.baseId)~="string" or #record.baseId~=32 or not record.baseId:match("^[a-f0-9]+$")
        or not Runtime.savedJSONValid(SETTINGS_FILE,record.base) or not Runtime.settingsPolicyComplete(record.base) then return nil end
    local fields=Runtime.deviceSeedFields(record.base,record.baseId)
    for key,value in pairs(record.patch) do
        local normalized=Runtime.settingValue(key,value)
        if normalized==nil then return nil end
        fields[key]={value=normalized,clock=record.clock,id=record.id,approval={}}
    end
    return {format=71,id=id,clock=record.clock,fields=fields,recoveries={}}
end

function Runtime.deviceMergeInto(fields,recoveries,record)
    for key,field in pairs(record.fields) do
        if Runtime.settingsDefaults[key]~=nil and Runtime.deviceFieldWins(field,fields[key],key) then fields[key]=field end
    end
    for token in pairs(record.recoveries) do recoveries[token]=true end
end

function Runtime.deviceStateCovers(record,other)
    for token in pairs(other.recoveries) do if not record.recoveries[token] then return false end end
    for key,old in pairs(other.fields) do
        local field=record.fields[key]
        if not field or Runtime.deviceFieldWins(old,field,key) then return false end
        if field.clock==old.clock and field.id==old.id and field.value~=old.value then return false end
    end
    return true
end

function Runtime.devicePolicy(fields,recoveries)
    local data={settingsScope="device",settingsProfileVersion=71}
    for key,field in pairs(fields) do data[key]=field.value end
    local own=fields.autoTrade
    if data.autoTrade==true then
        for token in pairs(recoveries) do
            if not own.approval[token] then data.autoTrade=false break end
        end
    end
    return data
end

function Runtime.deviceDamage(path,text)
    local prior=Runtime.settingsDamaged[path]
    if not prior or prior.text~=text then prior={text=text,since=os.clock()} Runtime.settingsDamaged[path]=prior end
    -- A reader can observe an in-progress write. Give its writer a short
    -- chance to finish; stable damage is then recovered with ON revoked.
    return os.clock()-prior.since>=3
end

function Runtime.compactDeviceStates(record,rows,damaged)
    if type(delfile)~="function" then
        Runtime.storageIssue(SETTINGS_FILE,"DELFILE UNAVAILABLE: SETTINGS COMPACTION PAUSED","maintenance")
        return
    end
    local backup
    for _,row in ipairs(rows) do
        if row.path~=record.path and Runtime.deviceStateCovers(record,row.state)
            and (not backup or row.state.clock>backup.state.clock
                or row.state.clock==backup.state.clock and row.path>backup.path) then backup=row end
    end
    local failures=0
    for _,row in ipairs(rows) do
        if row~=backup and row.path~=record.path and Runtime.deviceStateCovers(record,row.state) then
            local ok,removed=pcall(function() delfile(row.path) return not isfile(row.path) end)
            if ok and removed then
                Runtime.settingsJournalCache[row.name or row.path]=nil Runtime.settingsJournalSeen[row.name or row.path]=nil
            else failures+=1 end
        end
    end
    for _,bad in ipairs(damaged or {}) do
        if bad.path~=Runtime.settingsJournalMarker then
            local archive=bad.path..".bad"
            local ok=pcall(function()
                writefile(archive,bad.text)
                assert(readfile(archive)==bad.text,"QUARANTINE NOT VERIFIED")
                delfile(bad.path)
                assert(not isfile(bad.path),"QUARANTINE REMOVAL NOT VERIFIED")
            end)
            if ok then Runtime.settingsDamaged[bad.path]=nil Runtime.settingsJournalCache[bad.name or bad.path]=nil else failures+=1 end
        end
    end
    Runtime.storageIssue(SETTINGS_FILE,failures>0 and "SETTINGS COMPACTION RETRY REQUIRED" or nil,"maintenance")
end

function Runtime.publishDeviceState(record,rows,damaged)
    local path=Runtime.settingsJournalPrefix..record.id..".json"
    local encoded=HttpService:JSONEncode(record)
    assert(Runtime.fileWriteAllowed(),"STORAGE WRITE CANCELLED")
    if not isfile(path) or readfile(path)~=encoded then writefile(path,encoded) end
    assert(Runtime.fileWriteAllowed() and readfile(path)==encoded,"DEVICE STATE NOT VERIFIED")
    -- The marker is redundant once a valid full snapshot exists. It never
    -- needs to be trusted instead of the snapshots themselves.
    if not isfile(Runtime.settingsJournalMarker) or readfile(Runtime.settingsJournalMarker)~="JOURNAL_V71" then
        writefile(Runtime.settingsJournalMarker,"JOURNAL_V71")
    end
    assert(readfile(Runtime.settingsJournalMarker)=="JOURNAL_V71","JOURNAL MARKER NOT VERIFIED")
    Runtime.settingsJournalCache[path]=record
    Runtime.settingsJournalSeen[path]=record
    Runtime.compactDeviceStates({path=path,fields=record.fields,recoveries=record.recoveries},rows or {},damaged)
    return path
end

function Runtime.scanDeviceStates()
    local paths=listfiles("")
    assert(type(paths)=="table","SETTINGS DIRECTORY UNREADABLE")
    local rows,damaged,present={}, {}, {} local missing=false
    for _,path in pairs(paths) do
        if type(path)=="string" then
            local name=path:gsub("\\","/"):match("([^/]+)$") or path
            local id=name:match("^am_trade_device_v1171_state_([a-f0-9]+)%.json$")
                or name:match("^am_trade_device_v1170_evt_([a-f0-9]+)%.json$")
            if id and #id==32 then
                if present[name] then continue end
                present[name]=true
                local cached=Runtime.settingsJournalCache[name]
                if cached then rows[#rows+1]={path=path,name=name,state=cached}
                else
                    local ok,text=pcall(readfile,path)
                    if not ok or type(text)~="string" then
                        if isfile(path) then error("SETTINGS RECORD UNREADABLE") else missing=true end
                    else
                        local decoded,value=pcall(HttpService.JSONDecode,HttpService,text)
                        local state=decoded and (Runtime.deviceStateValid(value,id) and value or Runtime.convertDeviceEvent(value,id)) or nil
                        if state then
                            Runtime.settingsJournalCache[name]=state
                            Runtime.settingsDamaged[path]=nil
                            rows[#rows+1]={path=path,name=name,state=state}
                        else damaged[#damaged+1]={path=path,name=name,text=text,token="damaged:"..name} end
                    end
                end
            end
        end
    end
    return rows,damaged,present,missing
end

function Runtime.readDeviceJournalStep()
    assert(type(listfiles)=="function","DEVICE SETTINGS REQUIRE LISTFILES")
    local rows,damaged,present,missing=Runtime.scanDeviceStates()
    if missing then rows,damaged,present=Runtime.scanDeviceStates() end
    local marker=isfile(Runtime.settingsJournalMarker) and readfile(Runtime.settingsJournalMarker) or nil
    if marker and marker~="JOURNAL_V70" and marker~="JOURNAL_V71" then
        damaged[#damaged+1]={path=Runtime.settingsJournalMarker,text=marker,token="damaged:journal-marker"}
    end
    local fields,recoveries={},{}
    for _,row in ipairs(rows) do
        Runtime.deviceMergeInto(fields,recoveries,row.state)
        Runtime.settingsJournalClock=math.max(Runtime.settingsJournalClock,row.state.clock)
    end
    for path,state in pairs(Runtime.settingsJournalSeen) do
        if not present[path] and not Runtime.deviceStateCovers({fields=fields,recoveries=recoveries},state) then
            Runtime.deviceMergeInto(fields,recoveries,state)
            recoveries["missing:"..(path:gsub("\\","/"):match("([^/]+)$") or path)]=true
        end
    end
    for _,bad in ipairs(damaged) do
        if not Runtime.deviceDamage(bad.path,bad.text) then return nil,"ERROR","INCOMPLETE SETTINGS WRITE; RETRYING" end
        recoveries[bad.token]=true
    end
    if not next(fields) then
        if #damaged==0 and not marker then
            local saved,status,origin=Runtime.settingsJournalReadLegacy(SETTINGS_FILE)
            if status=="READ" then Runtime.settingsJournalBase=shallowCopy(saved) end
            return saved,status,origin
        end
        fields=Runtime.deviceSeedFields(Runtime.settingsDefaults,string.rep("0",32))
        recoveries["missing:journal-data"]=true
    end
    local effective=Runtime.devicePolicy(fields,recoveries)
    assert(Runtime.savedJSONValid(SETTINGS_FILE,effective) and Runtime.settingsPolicyComplete(effective),"INVALID MERGED DEVICE POLICY")
    local maintenance=#damaged>0 or #rows>4 or #rows==0 and marker~=nil
    for path in pairs(Runtime.settingsJournalSeen) do if not present[path] then maintenance=true break end end
    if maintenance then
        local anchor
        local combined={fields=fields,recoveries=recoveries}
        for _,row in ipairs(rows) do
            local name=row.name or row.path
            if name:match("^am_trade_device_v1171_state_") and Runtime.deviceStateCovers(row.state,combined)
                and (not anchor or row.state.clock>anchor.state.clock) then anchor=row end
        end
        if anchor then
            -- A previous checkpoint may already cover the union. Retrying GC
            -- must not create another file on every poll if deletion fails.
            Runtime.compactDeviceStates({path=anchor.path,fields=fields,recoveries=recoveries},rows,damaged)
        else
            local record={format=71,id=Runtime.newDeviceRecordID(),clock=Runtime.nextDeviceRecordClock(),fields=fields,recoveries=recoveries}
            assert(Runtime.deviceStateValid(record,record.id),"INVALID RECOVERY SNAPSHOT")
            Runtime.publishDeviceState(record,rows,damaged)
            local path=Runtime.settingsJournalPrefix..record.id..".json"
            rows={{path=path,name=path,state=record}}
        end
    end
    Runtime.settingsJournalSeen={}
    for _,row in ipairs(rows) do
        local name=row.name or row.path
        if Runtime.settingsJournalCache[name] then Runtime.settingsJournalSeen[name]=row.state end
    end
    Runtime.settingsJournalFields,Runtime.settingsJournalRecoveries=fields,recoveries
    Runtime.settingsJournalRows={}
    for _,row in ipairs(rows) do
        if Runtime.settingsJournalCache[row.name or row.path] then Runtime.settingsJournalRows[#Runtime.settingsJournalRows+1]=row end
    end
    Runtime.settingsJournalBase=shallowCopy(effective)
    Runtime.settingsJournalBaseID=fields.autoTrade.id
    Runtime.fileObserved[SETTINGS_FILE]=true
    Runtime.fileLastGood[SETTINGS_FILE]=HttpService:JSONEncode(effective)
    Runtime.fileReadBlocked[SETTINGS_FILE]=nil
    Runtime.storageIssue(SETTINGS_FILE,nil,"read")
    if next(recoveries) and effective.autoTrade==false then
        Runtime.storageIssue(SETTINGS_FILE,"RECOVERED SETTINGS; REVIEW BEFORE ENABLING AUTO TRADE","recovery")
    else Runtime.storageIssue(SETTINGS_FILE,nil,"recovery") end
    return effective,"READ","JOURNAL"
end

function Runtime.readSavedJSON(path,forCommit)
    if path~=SETTINGS_FILE then return Runtime.settingsJournalReadLegacy(path,forCommit) end
    local called,saved,status,origin=Runtime.runStorageBounded(Runtime.readDeviceJournalStep)
    if not called or status=="ERROR" then
        Runtime.fileReadBlocked[path]=true
        Runtime.storageIssue(path,tostring(called and origin or saved),"read")
        return nil,"ERROR",tostring(called and origin or saved)
    end
    Runtime.settingsVerifiedAt=os.clock()
    return saved,status,origin
end

function Runtime.commitDeviceSettings(pending)
    local record=pending.deviceRecord
    if type(record)~="table" or record.format~=71 then
        local saved,status=Runtime.readSavedJSON(SETTINGS_FILE)
        if status=="ERROR" then return false,"SETTINGS RECOVERY REQUIRED" end
        local id=Runtime.newDeviceRecordID()
        -- Allocate after reading the current frontier. A stale wall clock or
        -- an old queued UI timestamp must never put a new OFF before an ON.
        local clock=Runtime.nextDeviceRecordClock()
        local fields=shallowCopy(Runtime.settingsJournalFields or Runtime.deviceSeedFields(saved or Runtime.settingsJournalBase or Runtime.settingsDefaults,id))
        local recoveries=Runtime.copyApproval(Runtime.settingsJournalRecoveries)
        for key,value in pairs(pending.data) do
            if Runtime.settingsDefaults[key]~=nil and (not pending.changes or pending.changes[key]) then
                local normalized=Runtime.settingValue(key,value)
                if normalized==nil then return false,"INVALID SETTINGS PATCH" end
                fields[key]={value=normalized,clock=clock,id=id,
                    approval=key=="autoTrade" and normalized==true and Runtime.copyApproval(pending.recoveryApproval) or {}}
            end
        end
        record={format=71,id=id,clock=clock,fields=fields,recoveries=recoveries}
        if not Runtime.deviceStateValid(record,id) then return false,"INVALID DEVICE SNAPSHOT" end
        pending.deviceRecord=record
    end
    Runtime.publishDeviceState(record,Runtime.settingsJournalRows or {})
    Runtime.settingsJournalFields,Runtime.settingsJournalRecoveries=record.fields,record.recoveries
    Runtime.settingsJournalBaseID=record.fields.autoTrade.id
    Runtime.storageIssue(SETTINGS_FILE,nil,"write")
    return true
end


function Runtime.disarmTeleportResume()
    local flagFile = "am_analyzer_resume_" .. tostring(LocalPlayer.UserId) .. ".flag"
    local ok, err = pcall(function()
        assert(type(writefile)=="function" and type(readfile)=="function", "FILE API UNAVAILABLE")
        writefile(flagFile, "STOP")
        assert(readfile(flagFile)=="STOP", "STOP FLAG NOT VERIFIED")
    end)
    Runtime.resumeDisarmFailed = not ok
    if not ok then Runtime.storageIssue(flagFile, tostring(err):sub(1,120), "write")
    else Runtime.storageIssue(flagFile, nil, "write") end
    return ok
end

function Runtime.pendingSettings()
    local queue = ENV.__AM_ANALYZER_SETTINGS_PENDING
    local pending = type(queue) == "table" and queue[tostring(LocalPlayer.UserId)]
    if type(pending) == "table" and Runtime.savedJSONValid(SETTINGS_FILE, pending.data) then return pending end
    return nil
end

function Runtime.applySavedSettings(saved, preserveLocal)
    if type(saved) ~= "table" then return end
    local completePolicy = Runtime.settingsPolicyComplete(saved)
    local requestedOn = saved.autoTrade == true or saved.autoTrade == "true"
    for key,value in pairs(saved) do
        local default = Runtime.settingsDefaults[key]
        if not preserveLocal or Runtime.settingsLocalOverrides[key] == nil then
            if type(default) == "number" then
                local parsed = num(value)
                if parsed then Settings[key]=Runtime.numberValue(key,parsed) end
            elseif type(default) == "boolean" then
                if type(value)=="boolean" then Settings[key]=value
                elseif value=="true" then Settings[key]=true
                elseif value=="false" then Settings[key]=false end
            elseif type(default)=="string" and type(value)=="string" then Settings[key]=value end
        end
    end
    -- Also guard direct recovery/queued overrides, which do not necessarily
    -- pass through the file validator. Never restore ON from a partial patch.
    if not completePolicy and (requestedOn or Settings.autoTrade == true) then
        Settings.autoTrade = false
        Runtime.storageIssue(SETTINGS_FILE, "INCOMPLETE AUTO TRADE POLICY; AUTOMATION OFF", "read")
        if Runtime.requestStopAcceptance then pcall(Runtime.requestStopAcceptance) end
        Runtime.disarmTeleportResume()
    end
end

do

    local saved = nil
    local status,origin
    saved, status, origin = loadJSON(SETTINGS_FILE)
    Runtime.settingsBootSnapshot=type(saved)=="table" and shallowCopy(saved) or nil
    Runtime.settingsNeedMigration = origin == "LEGACY" or origin == "LEGACY_BACKUP" or origin=="STAGING" or origin=="OFF_STAGE" or origin=="BACKUP"
    Runtime.settingsReadFailed = status == "ERROR"
    Runtime.applySavedSettings(saved)
    local pending = Runtime.pendingSettings()
    if pending and (pending.revision == 50 or pending.revision == 51 or pending.revision == 52 or pending.revision == 53 or pending.revision == 54 or pending.revision == 55 or pending.revision == 56 or pending.revision == 57 or pending.revision == 58 or pending.revision == 59 or pending.revision == 60 or pending.revision == 61 or pending.revision == 62 or pending.revision == 63 or pending.revision == 64 or pending.revision == 65 or pending.revision == 66 or pending.revision == 67 or pending.revision == 68 or pending.revision == 69 or pending.revision == 70 or pending.revision == 71) then
        local edits = pending.overrides or {}
        Runtime.applySavedSettings((pending.needsRecovery or status == "ERROR") and edits or pending.data)
        Runtime.settingsLocalOverrides = shallowCopy(edits)
        if status ~= "ERROR" then
            pending.data = shallowCopy(Settings)
            pending.needsRecovery = false
        end
    elseif pending then
        -- Old queues had no provenance and could contain boot defaults.
        -- Retain their explicit OFF safety, never their unverified allowlist.
        if pending.data.autoTrade == false then
            Settings.autoTrade = false
            Runtime.settingsLocalOverrides.autoTrade = false
        end
        ENV.__AM_ANALYZER_SETTINGS_PENDING[tostring(LocalPlayer.UserId)] = nil
    end
    if origin == "STAGING" or origin == "OFF_STAGE" or origin == "BACKUP" or origin == "LEGACY_BACKUP" or (ENV.__AM_ANALYZER_EXPLICIT_STOP and ENV.__AM_ANALYZER_EXPLICIT_STOP[tostring(LocalPlayer.UserId)]) then
        Settings.autoTrade = false
        Runtime.settingsLocalOverrides.autoTrade = false
        pending = Runtime.pendingSettings()
        if pending then
            pending.data.autoTrade=false
            pending.overrides=pending.overrides or {}
            pending.overrides.autoTrade=false
        end
    end
end

function Runtime.normalizeSettings()
-- Saved settings from older versions may not have the new fields, and an
-- old/corrupt settings file could theoretically leave both automation modes
-- enabled. Normalize everything once at boot.
Settings.minValueMode =
    tostring(Settings.minValueMode or "ALL"):upper()

if
    Settings.minValueMode ~= "ALL"
    and Settings.minValueMode ~= "SEPARATE"
then
    Settings.minValueMode = "ALL"
end

Settings.myMinItemValue =
    math.max(0.0005, tonumber(Settings.myMinItemValue) or 0.0005)

Settings.theirMinItemValue =
    math.max(0.0005, tonumber(Settings.theirMinItemValue) or 0.0005)

Settings.allMinItemValue =
    math.max(0.0005, tonumber(Settings.allMinItemValue) or 0.0005)

Settings.itemMinimumWinPercent =
    math.clamp(tonumber(Settings.itemMinimumWinPercent) or 15, 0, 500)

-- V11.7.10 timing migration. Existing users keep the same settings file,
-- so force the new wait-window defaults once instead of silently loading
-- the old 25s / 40s values forever.
if tonumber(Settings.waitWindowProfile) ~= 1 then
    Settings.firstItemTimeout = 50
    Settings.addTimeout = 70
    Settings.showcaseDelay = 5
    Settings.maxTradeSeconds = math.max(600, tonumber(Settings.maxTradeSeconds) or 0)
    Settings.waitWindowProfile = 1
end

-- V11.7.16 ASK ADD migration. Old default was 70 seconds. Move that
-- default to 100 once, but preserve a custom value the user already chose.
if tonumber(Settings.askAddWindowProfile) ~= 1 then
    if
        tonumber(Settings.addTimeout) == nil
        or math.abs(
            (tonumber(Settings.addTimeout) or 0)
            - 70
        ) < 0.000001
    then
        Settings.addTimeout = 100
    end

    Settings.askAddWindowProfile = 1
end

Settings.firstItemTimeout =
    math.max(5, tonumber(Settings.firstItemTimeout) or 50)

Settings.addTimeout =
    math.max(5, tonumber(Settings.addTimeout) or 100)

Settings.unknownBlockTimeout =
    math.max(5, tonumber(Settings.unknownBlockTimeout) or 65)

Settings.excludeUnwantedIncomingNoPotion =
    Settings.excludeUnwantedIncomingNoPotion ~= false

Settings.showcaseDelay =
    math.max(0, tonumber(Settings.showcaseDelay) or 5)

Settings.maxTradeSeconds =
    math.max(180, tonumber(Settings.maxTradeSeconds) or 600)

Settings.secondConfirmDelay =
    math.max(0, tonumber(Settings.secondConfirmDelay) or 10)

Settings.partnerRebuildDelay =
    math.max(0, tonumber(Settings.partnerRebuildDelay) or 10)

-- V11.7.19 PLAZA HOP migration. The previous default was 20 minutes.
-- Move that default to 15 once, while preserving any other custom value.
if tonumber(Settings.plazaHopProfile) ~= 1 then
    if
        tonumber(Settings.plazaHopMinutes) == nil
        or math.abs(
            (tonumber(Settings.plazaHopMinutes) or 0)
            - 20
        ) < 0.000001
    then
        Settings.plazaHopMinutes = 15
    end

    Settings.plazaHopProfile = 1
end

Settings.plazaHopMinutes =
    math.max(0, tonumber(Settings.plazaHopMinutes) or 15)

if Settings.plazaAutoRoute == nil then
    Settings.plazaAutoRoute = true
else
    Settings.plazaAutoRoute =
        Settings.plazaAutoRoute == true
end


end
Runtime.normalizeSettings()
Runtime.settingsBaseline()
Runtime.settingsAuthorityPolicy=not Runtime.settingsReadFailed and shallowCopy(Settings) or nil

local AutoTradeGeneration = 0
local Gui

function Runtime.incomingItemIgnoreReason(item, options)
    if options and options.demandSide == "mine" then return nil end
    if Runtime.isExcludedTradeItem(item) and (not options or options.demandSide=="theirs"
        or options.ignoreIncomingEggs==true or options.ignoreUnwantedIncomingNoPotion==true) then
        local name=normalize(getItemName(item))
        return (name=="cookie" or name=="cokkie") and "EXCLUDED ITEM" or "EXCLUDED PET WEAR"
    end
    if normalize(getItemName(item)) == normalize("Royal Fairytale Egg") then
        local entry, source = findAMVGG(item)
        if entry and source == "eggs" then return nil end
    end
    if (not options or options.ignoreIncomingEggs == true) and CommonPetFilter.isIgnoredIncomingEgg(item) then
        return "IGNORED EGG"
    end
    if Settings.excludeUnwantedIncomingNoPotion and (not options or options.ignoreUnwantedIncomingNoPotion == true) then
        local ignored, reason = CommonPetFilter.shouldIgnoreIncoming(item)
        if ignored then return reason end
    end
    return nil
end

local function activeMinItemValue(side)

    if Settings.minValueMode == "ALL" then
        return
            math.max(
                0,
                tonumber(Settings.allMinItemValue)
                or 0
            )
    end

    if side == "theirs" then
        return
            math.max(
                0,
                tonumber(Settings.theirMinItemValue)
                or 0
            )
    end

    return
        math.max(
            0,
            tonumber(Settings.myMinItemValue)
            or 0
        )
end


function Runtime.scheduleSettingsRetry()
    if not Runtime.alive() or Runtime.settingsRetryScheduled or not Runtime.pendingSettings() then return end
    if type(Runtime.task.delay) ~= "function" then return end
    Runtime.settingsRetryScheduled = true
    Runtime.task.delay(1, function()
        Runtime.settingsRetryScheduled = nil
        if Runtime.alive() and Runtime.pendingSettings() then Runtime.flushSettings() end
        Runtime.scheduleSettingsRetry()
    end)
end

function Runtime.flushSettingsStep()
    if not Runtime.fileWriteAllowed() then return false, "STORAGE WRITE CANCELLED" end
    local retryRecord=Runtime.pendingSettings()
    if (Runtime.settingsReadFailed or Runtime.fileReadBlocked[SETTINGS_FILE]) and not (retryRecord and retryRecord.deviceRecord) then
        if not Runtime.configurationReady or not Runtime.configurationReady() then
            Runtime.scheduleSettingsRetry()
            return false, "SETTINGS RECOVERY REQUIRED"
        end
    end
    if Runtime.storageWriterActive("settings") then Runtime.scheduleSettingsRetry() return false,"SETTINGS SAVE QUEUED" end
    local owner=coroutine.running()
    Runtime.settingsWriter=owner
    Runtime.settingsWriterDeadline=os.clock()+8
    local queue = ENV.__AM_ANALYZER_SETTINGS_PENDING
    local account = tostring(LocalPlayer.UserId)
    local ok, err = true, nil
    while Runtime.fileWriteAllowed() do
        local pending = Runtime.pendingSettings()
        if not pending then break end
        ok, err = Runtime.commitDeviceSettings(pending)
        if not ok then break end
        Runtime.settingsObserved = shallowCopy(pending.data)
        Runtime.settingsBootSnapshot=shallowCopy(pending.data)
        Runtime.settingsNeedMigration=false
        if queue[account] == pending then
            queue[account] = nil
            Runtime.settingsLocalOverrides={}
            local intent=pending.enableIntent
            if intent and intent==Runtime.resumeEnableIntent and Settings.autoTrade==true
                and pending.data.autoTrade==true and intent.generation==(Runtime.resumeGeneration or 0) then
                if ENV.__AM_ANALYZER_EXPLICIT_STOP then ENV.__AM_ANALYZER_EXPLICIT_STOP[account]=nil end
                Runtime.resumeEnableIntent=nil
            end
        end
        -- A newer snapshot queued during a yielding write is committed next.
    end
    if Runtime.settingsWriter==owner then Runtime.settingsWriter,Runtime.settingsWriterDeadline=nil,nil end
    if Runtime.pendingSettings() then Runtime.scheduleSettingsRetry() end
    return ok, err
end

function Runtime.flushSettings()
    local called,saved,why=Runtime.runStorageBounded(Runtime.flushSettingsStep)
    Runtime.storageWriterActive("settings")
    if not called then
        why,saved=saved,false
        if Runtime.alive() then Runtime.storageIssue(SETTINGS_FILE,tostring(why),"write") end
    end
    if Runtime.pendingSettings() then Runtime.scheduleSettingsRetry() end
    return saved==true,why
end


local function saveSettings(origin)
    local unreadable = Runtime.settingsReadFailed or Runtime.fileReadBlocked[SETTINGS_FILE]
    if origin == "boot" and unreadable then return false, "SETTINGS RECOVERY REQUIRED" end
    if origin=="boot" and not Runtime.settingsNeedMigration and not Runtime.pendingSettings()
        and Runtime.settingsValuesEqual(Settings,Runtime.settingsBootSnapshot) then return true end
    if origin ~= "boot" then Runtime.captureSettingsEdits() end
    local deviceChanges=Runtime.deviceSettingsChanges(origin)
    if Runtime.settingsJournalBaseID and not next(deviceChanges) and not Runtime.pendingSettings() then return true end
    local enableIntent
    if origin ~= "boot" and Settings.autoTrade==true then
        enableIntent={generation=Runtime.resumeGeneration or 0}
        Runtime.resumeEnableIntent=enableIntent
    end
    ENV.__AM_ANALYZER_SETTINGS_PENDING = ENV.__AM_ANALYZER_SETTINGS_PENDING or {}
    Runtime.settingsAuthorityPolicy=nil
    Runtime.deviceSyncAt=0
    ENV.__AM_ANALYZER_SETTINGS_PENDING[tostring(LocalPlayer.UserId)] = {
        data=shallowCopy(Settings), overrides=shallowCopy(Runtime.settingsLocalOverrides),
        needsRecovery=unreadable == true, revision=71, enableIntent=enableIntent,changes=deviceChanges,
        recoveryApproval=Runtime.copyApproval(Runtime.settingsJournalRecoveries),
        recordID=Runtime.newDeviceRecordID(),recordClock=Runtime.nextDeviceRecordClock(),
    }
    local ok, err = Runtime.flushSettings()
    if not ok then Runtime.scheduleSettingsRetry() end
    return ok, err
end

if Runtime.settingsNeedMigration and not Runtime.settingsReadFailed then saveSettings("boot") end


--============================================================
-- FIRST SEEN DATABASE
--============================================================

function Runtime.policySignature()
    local keys = {
        "allowedItems", "minValueMode", "allMinItemValue", "myMinItemValue", "theirMinItemValue",
        "itemMinimumWinPercent", "newItemHours", "blockEstimated", "allowEstimatedOwnPets",
        "excludeUnwantedIncomingNoPotion", "minProfitPercent", "maxOurItems", "optimizerBeam",
    }
    local values = {}
    for _, key in ipairs(keys) do values[#values + 1] = key .. "=" .. tostring(Settings[key]) end
    return table.concat(values, "|")
end

function Runtime.requestRiskActive()
    local pending = ENV.__AM_ANALYZER_REQUEST_RISK
    if type(pending) ~= "table" or pending.account ~= LocalPlayer.UserId then return nil end
    if num(pending.expires) and os.clock() < pending.expires then return pending end
    if ENV.__AM_ANALYZER_REQUEST_RISK == pending then ENV.__AM_ANALYZER_REQUEST_RISK = nil end
    return nil
end

function Runtime.disableAutomation()
    -- Revoke authority and request Unaccept before any executor/file API.
    if Runtime.permissionFailure then Runtime.permissionRetryArmed=true end
    Runtime.resumeEnableIntent=nil
    Settings.autoTrade=false
    Runtime.settingsLocalOverrides.autoTrade=false
    ENV.__AM_ANALYZER_EXPLICIT_STOP=ENV.__AM_ANALYZER_EXPLICIT_STOP or {}
    ENV.__AM_ANALYZER_EXPLICIT_STOP[tostring(LocalPlayer.UserId)]=true
    Runtime.resumeGeneration=(Runtime.resumeGeneration or 0)+1
    AutoTradeGeneration+=1
    if Runtime.requestStopAcceptance then Runtime.requestStopAcceptance() end
    local state=Runtime.state
    if state then
        state.requestSendingAt,state.requestUncertainUntil,state.target,state.requestStarted=nil,nil,nil,nil
        state.chatAskAttempts,state.askSent=nil,nil
        state.optimizedSignature,state.acceptReadySignature,state.acceptReadySince=nil,nil,nil
        state.policySignature,state.optimizedOurSignature,state.confirmPending=nil,nil,nil
        state.confirmationKey,state.confirmationAt=nil,nil
    end
    -- These best-effort actions must not hold the OFF handler at a yield.
    -- Durable settings still use the existing pending snapshot/retry mechanism.
    if Runtime.flow then Runtime.atomicCheck(function() Runtime.flow.stop("Auto Trade disabled") return true end) end
    if Runtime.cancelPlazaRouting then Runtime.atomicCheck(function() Runtime.cancelPlazaRouting() return true end) end
    if Runtime.disarmTeleportResume then
        local completed=Runtime.atomicCheck(function() return Runtime.disarmTeleportResume() end)
        if completed~=true then Runtime.resumeDisarmFailed=true end
    end
end


Runtime.fileSchemas[FIRST_SEEN_FILE] = function(data)
    if type(data.items) ~= "table" or type(data.initialized) ~= "boolean" then return false end
    if data.baselines ~= nil then
        if type(data.baselines) ~= "table" then return false end
        local count = 0
        for source, established in pairs(data.baselines) do
            count += 1
            if count > 32 or type(source) ~= "string" or #source > 40
                or not source:match("^[a-z][a-z0-9_]*$") or type(established) ~= "boolean" then return false end
        end
    end
    return true
end

function Runtime.historyBaselines(history)
    if type(history.baselines) == "table" then return history.baselines end
    local baselines = {}
    -- Migrate legacy history by the catalogs actually represented in it.
    -- Missing catalogs are not treated as previously baselined merely
    -- because the old global initialized flag was set by another catalog.
    if history.initialized == true then
        for id in pairs(history.items or {}) do
            local source = type(id) == "string" and id:match("^([a-z][a-z0-9_]*):")
            if source then baselines[source] = true end
        end
    end
    history.baselines = baselines
    return baselines
end
local FirstSeen = nil
do
    local status
    local origin
    local called
    called,FirstSeen,status,origin=Runtime.runStorageBounded(function() return loadJSON(FIRST_SEEN_FILE) end)
    if called~=true then
        Runtime.storageIssue(FIRST_SEEN_FILE,tostring(FirstSeen or "HISTORY READ TIMEOUT"),"read")
        Runtime.fileReadBlocked[FIRST_SEEN_FILE]=true
        FirstSeen,status,origin=nil,"ERROR",nil
    end
    Runtime.firstSeenDirty = origin ~= nil
    Runtime.firstSeenReadFailed = status == "ERROR"
    Runtime.firstSeenDurable = status == "READ"
end
if type(FirstSeen) ~= "table" then
    FirstSeen = {initialized = Runtime.firstSeenReadFailed, items = {}}
end

if type(FirstSeen.items) ~= "table" then
    FirstSeen.items, FirstSeen.initialized = {}, true
    Runtime.firstSeenReadFailed = true
    Runtime.fileReadBlocked[FIRST_SEEN_FILE] = true
    Runtime.storageIssue(FIRST_SEEN_FILE, "INVALID HISTORY SCHEMA")
end

local function initializeHistoryBaselines()
    local migrate = FirstSeen.initialized == true and FirstSeen.baselines == nil
    Runtime.historyBaselines(FirstSeen)
    if migrate and not Runtime.firstSeenReadFailed then
        Runtime.firstSeenDirty = true
        Runtime.firstSeenDurable = false
        Runtime.historyRevision = (Runtime.historyRevision or 0) + 1
    end
end
initializeHistoryBaselines()

function Runtime.scheduleHistoryRetry()
    if not Runtime.alive() or not Runtime.firstSeenDirty or Runtime.historyRetryScheduled then return end
    if type(Runtime.task.delay) ~= "function" then return end
    Runtime.historyRetryScheduled=true
    Runtime.task.delay(math.min(5,1+(Runtime.historyFailures or 0)),function()
        Runtime.historyRetryScheduled=nil
        if Runtime.alive() and Runtime.firstSeenDirty then
            Runtime.runBounded(function()
                if Runtime.storageReady(true) then Runtime.persistFirstSeen() end
            end,8,Runtime.alive)
            Runtime.scheduleHistoryRetry()
        end
    end)
end

function Runtime.historyWriterActive()
    return Runtime.storageWriterActive("history")
end

function Runtime.persistFirstSeenStep()
    if not Runtime.alive() or not Runtime.firstSeenDirty or FirstSeen.initialized~=true
        or Runtime.firstSeenReadFailed or Runtime.fileReadBlocked[FIRST_SEEN_FILE] then return false end
    if Runtime.historyWriterActive() then Runtime.scheduleHistoryRetry() return false end
    local owner=coroutine.running()
    Runtime.historyWriter=owner
    Runtime.historyWriterDeadline=os.clock()+8
    local revision=Runtime.historyRevision or 0
    local snapshot={initialized=FirstSeen.initialized,items=table.clone(FirstSeen.items),baselines=table.clone(Runtime.historyBaselines(FirstSeen))}
    local called,saved=pcall(saveJSON,FIRST_SEEN_FILE,snapshot)
    if Runtime.historyWriter==owner then Runtime.historyWriter,Runtime.historyWriterDeadline=nil,nil end
    local current=revision==(Runtime.historyRevision or 0)
    Runtime.firstSeenDirty=not (called and saved and current)
    Runtime.firstSeenDurable=not Runtime.firstSeenDirty
    Runtime.historyFailures=Runtime.firstSeenDurable and 0 or math.min(4,(Runtime.historyFailures or 0)+1)
    if Runtime.firstSeenDirty then Runtime.scheduleHistoryRetry() end
    return Runtime.firstSeenDurable
end

function Runtime.persistFirstSeen()
    local called,saved=Runtime.runStorageBounded(Runtime.persistFirstSeenStep)
    Runtime.historyWriterActive()
    if not called then
        Runtime.firstSeenDurable=false
        if Runtime.alive() then Runtime.storageIssue(FIRST_SEEN_FILE,tostring(saved),"write") end
    end
    if Runtime.firstSeenDirty then Runtime.scheduleHistoryRetry() end
    return called==true and saved==true
end


function Runtime.syncDeviceSettingsStep()
    local saved, status = loadJSON(SETTINGS_FILE)
    if status == "ERROR" then Runtime.settingsReadFailed = true return false end
    if status == "MISSING" then
        if Runtime.settingsJournalBaseID or Runtime.fileObserved[SETTINGS_FILE] then
            Runtime.settingsReadFailed = true return false
        end
        Runtime.settingsReadFailed, Runtime.fileReadBlocked[SETTINGS_FILE] = false, nil
        Runtime.settingsAuthorityPolicy = not Runtime.pendingSettings() and not Settings.autoTrade and shallowCopy(Settings) or nil
        return true
    end
    -- Only unsaved edits may mask another client's new preferences. Successful
    -- old edits are not permanent local overrides of the shared policy.
    local merged = shallowCopy(saved)
    local pending = Runtime.pendingSettings()
    for key, value in pairs(Settings) do
        if Runtime.settingsDefaults[key] ~= nil and value ~= Runtime.settingsObserved[key] then merged[key] = value end
    end
    if pending then
        for key in pairs(pending.changes or {}) do merged[key] = pending.data[key] end
    end
    local changed = not Runtime.settingsValuesEqual(Settings, merged)
    local wasOn = Settings.autoTrade
    if changed and (merged.autoTrade == false or merged.autoTrade == "false") and wasOn then Runtime.disableAutomation() end
    Runtime.applySavedSettings(merged, false)
    Runtime.normalizeSettings()
    if not pending then Runtime.settingsLocalOverrides = {} end
    if not pending and Settings.autoTrade and ENV.__AM_ANALYZER_EXPLICIT_STOP then
        ENV.__AM_ANALYZER_EXPLICIT_STOP[tostring(LocalPlayer.UserId)] = nil
    end
    Runtime.settingsReadFailed, Runtime.fileReadBlocked[SETTINGS_FILE] = false, nil
    Runtime.settingsBootSnapshot = shallowCopy(saved)
    Runtime.settingsBaseline()
    Runtime.settingsAuthorityPolicy = not pending and shallowCopy(Settings) or nil
    if changed then
        AutoTradeGeneration += 1
        Runtime.newPolicyEpoch = (Runtime.newPolicyEpoch or 0) + 1
        Runtime.nextNewExpiry, Runtime.inventorySignatureAt = nil, nil
        local state = Runtime.state
        if state then state.optimizedSignature, state.acceptReadySignature, state.acceptReadySince = nil, nil, nil end
        if Runtime.beginAcceptanceCancellation then Runtime.beginAcceptanceCancellation("Device policy changed") end
        if Runtime.refreshSettingsUI then Runtime.refreshSettingsUI() end
    end
    return true
end

function Runtime.syncDeviceSettings()
    if Runtime.deviceSyncBusy then return false end
    Runtime.deviceSyncBusy = true
    local called, ready = Runtime.runStorageBounded(Runtime.syncDeviceSettingsStep)
    Runtime.deviceSyncBusy = nil
    Runtime.deviceSyncAt = os.clock() + 2
    if not called then
        Runtime.settingsReadFailed = true
        Runtime.storageIssue(SETTINGS_FILE, tostring(ready), "read")
    end
    return called == true and ready == true
end

function Runtime.configurationReady()
    -- This is called by the router supervisor and send-time guards. It must
    -- perform no file I/O and must not wait for a suspended executor API.
    if os.clock() >= (Runtime.deviceSyncAt or 0) and not Runtime.deviceSyncBusy
        and type(Runtime.task.spawn) == "function" then Runtime.task.spawn(Runtime.syncDeviceSettings) end
    return not Runtime.settingsReadFailed and not Runtime.fileReadBlocked[SETTINGS_FILE]
        and not Runtime.pendingSettings() and Runtime.settingsVerifiedAt ~= nil
        and Runtime.settingsValuesEqual(Settings, Runtime.settingsAuthorityPolicy)
        and os.clock() - Runtime.settingsVerifiedAt <= 5
end


function Runtime.storageReadyStep(forHistoryUpdate)
    if not Runtime.configurationReady() then return false end
    -- Disabled novelty filtering needs no history. Keep damaged history
    -- intact so re-enabling the filter still requires verified recovery.
    if forHistoryUpdate~=true and (num(Settings.newItemHours) or 24)<=0 then return true end
    if Runtime.firstSeenReadFailed or Runtime.fileReadBlocked[FIRST_SEEN_FILE] then
        if os.clock() < (Runtime.savedRecoveryAt or 0) then return false end
        Runtime.savedRecoveryAt=os.clock()+3
        local saved,status=loadJSON(FIRST_SEEN_FILE)
        if status ~= "READ" then Runtime.firstSeenReadFailed=true return false end
        if Runtime.firstSeenDirty and FirstSeen.initialized==true then
            local merged=table.clone(saved.items)
            for id,value in pairs(FirstSeen.items) do
                local previous=merged[id]
                if type(value)=="number" then merged[id]=type(previous)=="number" and math.max(previous,value) or value end
            end
            local baselines = table.clone(Runtime.historyBaselines(saved))
            for source, established in pairs(Runtime.historyBaselines(FirstSeen)) do
                if established then baselines[source] = true end
            end
            FirstSeen={initialized=true,items=merged,baselines=baselines}
            Runtime.historyRevision=(Runtime.historyRevision or 0)+1
        else FirstSeen=saved end
        initializeHistoryBaselines()
        Runtime.firstSeenReadFailed=false
        Runtime.firstSeenDurable=not Runtime.firstSeenDirty
        Runtime.newPolicyEpoch=(Runtime.newPolicyEpoch or 0)+1
        Runtime.nextNewExpiry=nil
    end
    if Runtime.firstSeenDirty then
        Runtime.scheduleHistoryRetry()
        if forHistoryUpdate~=true and not Runtime.historyWriterActive() and os.clock()>=(Runtime.historyRetryAt or 0) then
            Runtime.historyRetryAt=os.clock()+3
            Runtime.persistFirstSeen()
        end
    end
    return forHistoryUpdate == true or (num(Settings.newItemHours) or 24)<=0 or Runtime.firstSeenDurable ~= false
end

function Runtime.storageReady(forHistoryUpdate)
    local called,ready=Runtime.runStorageBounded(function() return Runtime.storageReadyStep(forHistoryUpdate) end)
    return called==true and ready==true
end


local function entryID(
    source,
    key,
    entry
)

    if
        type(entry) == "table"
        and entry.id ~= nil
    then

        return
            tostring(
                entry.id
            )
    end

    return
        tostring(source)
        .. ":"
        .. tostring(key)
end


-- Older histories use entry.id (e.g. "101") without a source prefix.
-- Establish a previously seen source by matching its actual history keys to
-- a fresh catalog, even if an earlier startup already saved empty baselines.
-- Merely having an initialized global history does not baseline other sources.
function Runtime.inferHistoryBaseline(history, source, database)
    local baselines = Runtime.historyBaselines(history)
    if baselines[source] == true then return true, false end
    if history.initialized == true and type(database) == "table" and Runtime.categoryPriceReady(source) then
        for key, entry in pairs(database) do
            if history.items[entryID(source, key, entry)] ~= nil then
                baselines[source] = true
                return true, true
            end
        end
    end
    return false, false
end

function Runtime.firstSeenTimestamp(value, now)
    if type(value) ~= "number" or not num(value) or value < 0 or value > now + 60 then return nil end
    return value > now and now or value
end

function Runtime.repairFirstSeen(id, value)
    FirstSeen.items[id] = value
    Runtime.firstSeenDirty = true
    Runtime.historyRevision=(Runtime.historyRevision or 0)+1
    Runtime.newPolicyEpoch = (Runtime.newPolicyEpoch or 0) + 1
    Runtime.nextNewExpiry = nil
end

-- These IDs were observed in an archived AMVGG snapshot on 18 October.
-- The archive contains no release dates; its prices are never used here.
-- Previously unseen IDs start their own observation clock, even on first run.
Runtime.catalogObservedAt = 1792367999
Runtime.catalogObservedIDs = {}
do
    local archived = {
    eggs = [[
        64cbb91b3f8c3a7a78eede48
        64cbbca52446bd991c4ed3b5
        64cbbcd42446bd991c4ed3b6
        64cbbcf72446bd991c4ed3b7
        64cbbd122446bd991c4ed3b8
        64cbbd472446bd991c4ed3b9
        64cbbd692446bd991c4ed3ba
        64cbbdc82446bd991c4ed3bb
        64cbbe2e2446bd991c4ed3bc
        64cbbe5e2446bd991c4ed3bd
        64cbbe822446bd991c4ed3be
        64cce77e2446bd991c4ed3bf
        64cce8022446bd991c4ed3c0
        64cce84c2446bd991c4ed3c1
        64cce8b52446bd991c4ed3c2
        64ccea262446bd991c4ed3c3
        64d49358110e894cb96c268f
        64d4996f110e894cb96c2691
        64de16d37021949cb9ab9fba
        64df8af813794a76fe0bc03b
        6534e47c94eac817d6b67459
        66dda977e8981c25c181c9c4
        66dda98ae8981c25c181c9c5
        66dda9b8e8981c25c181c9c6
        66dda9cee8981c25c181c9c7
        670bd41a0932eb0782f3e0d2
        67f0ab9dabae89b678a25c94
        67f0abb3abae89b678a25c95
        689b9016011629b7bb7f1aaa
        689b9432011629b7bb7f1aab
        68a0966771a354b4863276c1
        68c578c3f9a418ea3b4b0198
        68c5793af9a418ea3b4b0199
        68c6aed45ddab6f21778bb41
        69a333cefc680d64e0e8692b
        69ac64d3fc680d64e0e86a8c
        6a0af3f541eb96d506308fc1
        6a0af42d41eb96d506308fc2
        6a0af45941eb96d506308fc3
        6a0af49c41eb96d506308fc4
        6a930e8027f127cc0e891064
        6aa450fe27f127cc0e8912f1
        6aad165e27f127cc0e8913e4
        6ab5296627f127cc0e8914de
    ]],
    food = [[
        64d4cdc12050d1fdab2b4182
        64d4ce0b2050d1fdab2b4183
        64d503ca53f0d49edb9f1be6
        64f192ae7196b4eb039ac09a
        64f194bc7196b4eb039ac09b
        6588f519d677a0140255eea6
        6588fb5bd677a0140255eea8
        6588fcd4d677a0140255eea9
        65cf9ac97ca8946035cc572b
        65cf9b687ca8946035cc572c
        65cf9bb07ca8946035cc572d
        65cf9c557ca8946035cc572e
        66e8f56ae8981c25c181c9c9
        6739ba040932eb0782f3e0e0
        683ddbc908e3d3b12d3803d5
        683ddc0908e3d3b12d3803d6
        683ddc1708e3d3b12d3803d7
        683ddc4608e3d3b12d3803d8
        683ddc5408e3d3b12d3803d9
        683ddc8908e3d3b12d3803da
        683ddc9a08e3d3b12d3803db
        683ddcca08e3d3b12d3803dc
        683ddcd608e3d3b12d3803dd
        683ddd0d08e3d3b12d3803de
        683ddd1a08e3d3b12d3803df
        683ddd5508e3d3b12d3803e0
        683ddd6308e3d3b12d3803e1
        683ddd9708e3d3b12d3803e2
        684464c408e3d3b12d380404
        68501ee9f8879759774dcc31
        6851ae42f8879759774dcc36
        6858cbb1f8879759774dcc5b
        685d66c3f8879759774dcc6d
        68660d8dd9913f89a9a6df74
        68660dbfd9913f89a9a6df75
        68660e09d9913f89a9a6df76
        689e05646c38d5e9f6f13701
        68d28ab55ddab6f21778bb80
        68d5585a5ddab6f21778bba3
        68d559055ddab6f21778bba4
        68d5595b5ddab6f21778bba5
        68d559bd5ddab6f21778bba6
        68d55a1a5ddab6f21778bba7
        69612a910e2d3da220d65d93
        698f4b74fc680d64e0e86710
        69b94990fc680d64e0e86b9e
        69b949d5fc680d64e0e86b9f
        69d0e4c1d677162ac1d6e7d7
        69f4c8c741eb96d506308d8d
        69fdfd0641eb96d506308e78
        6aad5d8e27f127cc0e891409
    ]],
    gifts = [[
        64e5db30dba250a806f0e0cb
        65cf542d7ca8946035cc5723
        65cf551a7ca8946035cc5724
        65cf82d97ca8946035cc5725
        65cf85217ca8946035cc5726
        65d089d74d0a14b1f9e05878
        65d0bd124d0a14b1f9e0587a
        66e8f5c3e8981c25c181c9ca
        681ca792e86a204e8bb964a9
        684e1738f8879759774dcc1c
        684e17b2f8879759774dcc1d
        684e1889f8879759774dcc1e
        684e1995f8879759774dcc20
        684e19f4f8879759774dcc21
        684e1a85f8879759774dcc22
        684e1adef8879759774dcc23
        684e1b82f8879759774dcc24
        684f142ef8879759774dcc27
        684f15ccf8879759774dcc28
        68660b2ed9913f89a9a6df73
        689e5a376c38d5e9f6f1370a
        68aa20a50a3094ef8139ff3e
        68aa210a0a3094ef8139ff3f
        68aa21350a3094ef8139ff40
        68aa21a30a3094ef8139ff41
        68aa22270a3094ef8139ff42
        68aa22e50a3094ef8139ff43
        68aa234e0a3094ef8139ff44
        68aa23c40a3094ef8139ff45
        68e5651507c3fcbaa65f19ce
        6942bf630e2d3da220d657cc
        6962a2e40e2d3da220d65deb
        6ac907d927f127cc0e89171b
        6ac9080927f127cc0e89171c
        6ac90b3427f127cc0e89171f
        6ac935b427f127cc0e891724
        6ac935ff27f127cc0e891725
        6ac9364027f127cc0e891726
        6ac9369827f127cc0e891727
        6ac936c627f127cc0e891728
        6ac9371e27f127cc0e891729
        6ac9377f27f127cc0e89172a
    ]],
    houses = [[
        68e12e261b26f21c101afa81
        68e12e261b26f21c101afa82
        68e12e261b26f21c101afa83
        68e12e261b26f21c101afa84
        68e12e261b26f21c101afa85
        68e12e261b26f21c101afa86
        68e12e261b26f21c101afa87
        68e12e261b26f21c101afa88
        68e12e261b26f21c101afa89
        68e12e261b26f21c101afa8a
        68e12e261b26f21c101afa8b
        68e12e261b26f21c101afa8c
        68e12e261b26f21c101afa8d
        68e12e261b26f21c101afa8e
        68e12e261b26f21c101afa8f
        68e1ee8e44a655a9099bc1d4
        68e1ee9d44a655a9099bc1d6
        68e1eea944a655a9099bc1d8
        68e5095307c3fcbaa65f19bf
        68e50c9807c3fcbaa65f19c0
        68e50d9307c3fcbaa65f19c1
        68e50ddc07c3fcbaa65f19c2
        68e50e0b07c3fcbaa65f19c3
        68e50e4207c3fcbaa65f19c4
        68e50e7607c3fcbaa65f19c5
        68e50ead07c3fcbaa65f19c6
        68e50ed807c3fcbaa65f19c7
        68e50f0d07c3fcbaa65f19c8
        68e50f4e07c3fcbaa65f19c9
        68e50f6b07c3fcbaa65f19ca
        68e5100e07c3fcbaa65f19cb
        68e510f807c3fcbaa65f19cc
        68e511c107c3fcbaa65f19cd
        697603f0fc680d64e0e861fb
        6a63dbda41eb96d506309b84
        6a9ae57527f127cc0e8911a2
        6ab6a84c27f127cc0e89151f
    ]],
    pets = [[
        64b0ecfb3db9ca8b7596dc20
        64b0ef9fca18db5174630884
        64b10aced913729f9db40647
        64b240565eb0a4c70cd01315
        64b241e45eb0a4c70cd01316
        64b2422c5eb0a4c70cd01317
        64b2425d5eb0a4c70cd01318
        64b243485eb0a4c70cd01319
        64b2436b5eb0a4c70cd0131a
        64b243b75eb0a4c70cd0131b
        64b2446e5eb0a4c70cd0131c
        64b244e25eb0a4c70cd0131d
        64b2451f5eb0a4c70cd0131e
        64b246335eb0a4c70cd0131f
        64b246685eb0a4c70cd01320
        64b246a95eb0a4c70cd01321
        64b246ce5eb0a4c70cd01322
        64b24c1c034c536ac3738a44
        64b2bf0c2f94ff8eefff2c5b
        64b2c0e768f623ee468f2946
        64b4a4ea51ca2e1263043cce
        64b67491137ba4f492f3afe1
        64b6a404137ba4f492f3afe2
        64b6a4e7137ba4f492f3afe3
        64b6a579137ba4f492f3afe4
        64b6a6fe137ba4f492f3afe5
        64b6a778137ba4f492f3afe6
        64b6a8fe137ba4f492f3afe7
        64b6a991137ba4f492f3afe8
        64c488d6137ba4f492f3afe9
        64c4893e137ba4f492f3afea
        64c489d7137ba4f492f3afeb
        64c48a47137ba4f492f3afec
        64c48a76137ba4f492f3afed
        64c48aee137ba4f492f3afee
        64c48c1e137ba4f492f3afef
        64c48c71137ba4f492f3aff0
        64c48cd3137ba4f492f3aff1
        64c48db7137ba4f492f3aff3
        64c48e20137ba4f492f3aff4
        64c48e92137ba4f492f3aff5
        64c48ef2137ba4f492f3aff6
        64c48f68137ba4f492f3aff7
        64c49119137ba4f492f3aff8
        64c491cf137ba4f492f3aff9
        64c492ac137ba4f492f3affa
        64c492de137ba4f492f3affb
        64c49331137ba4f492f3affc
        64c49371137ba4f492f3affd
        64c493b0137ba4f492f3affe
        64c493d9137ba4f492f3afff
        64c49434137ba4f492f3b000
        64c4947a137ba4f492f3b001
        64c49570137ba4f492f3b002
        64c4959c137ba4f492f3b003
        64c495d5137ba4f492f3b004
        64c49604137ba4f492f3b005
        64c5bc312ecb6add46f24698
        64c5bc9b2ecb6add46f24699
        64c5bcf32ecb6add46f2469a
        64c5bd4f2ecb6add46f2469b
        64c5be0e2ecb6add46f2469c
        64c5bf182ecb6add46f2469d
        64c5bf4e2ecb6add46f2469e
        64c5bf822ecb6add46f2469f
        64c5c2512ecb6add46f246a0
        64c5c2ef2ecb6add46f246a1
        64c5e27be4b5a4535e9f65a2
        64c5e2b3e4b5a4535e9f65a3
        64c5e524e4b5a4535e9f65a4
        64c5e596e4b5a4535e9f65a5
        64c5e709e4b5a4535e9f65a6
        64c5e752e4b5a4535e9f65a7
        64c5e7d2e4b5a4535e9f65a8
        64c5e817e4b5a4535e9f65a9
        64c5e871e4b5a4535e9f65aa
        64c5e8bce4b5a4535e9f65ab
        64c5e8f4e4b5a4535e9f65ac
        64c90862e48791d45f23c982
        64c90cfae48791d45f23c983
        64c90d19e48791d45f23c984
        64c910bee48791d45f23c986
        64c911c0e48791d45f23c987
        64c9133de48791d45f23c988
        64c9136ae48791d45f23c989
        64c91542e48791d45f23c98a
        64c91767e48791d45f23c98b
        64c91845e48791d45f23c98c
        64c91916e48791d45f23c98d
        64c9b5526c83cdf46c57fc2e
        64c9b5d66c83cdf46c57fc2f
        64c9b6096c83cdf46c57fc30
        64c9b6456c83cdf46c57fc31
        64c9b8bc6c83cdf46c57fc32
        64c9b8fd6c83cdf46c57fc33
        64c9e7136c83cdf46c57fc34
        64c9e73c6c83cdf46c57fc35
        64c9ea5a6c83cdf46c57fc36
        64c9eb546c83cdf46c57fc37
        64c9ebf56c83cdf46c57fc38
        64c9ee766c83cdf46c57fc39
        64c9ef3e6c83cdf46c57fc3a
        64c9f0d56c83cdf46c57fc3b
        64c9f2cd6c83cdf46c57fc3c
        64c9f6076c83cdf46c57fc3d
        64c9f6836c83cdf46c57fc3e
        64c9f7106c83cdf46c57fc3f
        64c9f7526c83cdf46c57fc40
        64c9f77b6c83cdf46c57fc41
        64c9f7cf6c83cdf46c57fc42
        64c9f7f96c83cdf46c57fc43
        64c9f8426c83cdf46c57fc44
        64c9f8976c83cdf46c57fc45
        64c9f9016c83cdf46c57fc46
        64ca023e6c83cdf46c57fc47
        64ca029a6c83cdf46c57fc48
        64ca03106c83cdf46c57fc49
        64ca7af86c83cdf46c57fc4a
        64ca7c756c83cdf46c57fc4b
        64ca7ce46c83cdf46c57fc4c
        64ca7dfe6c83cdf46c57fc4d
        64ca89ea6c83cdf46c57fc4e
        64ca8a2b6c83cdf46c57fc4f
        64ca8a4b6c83cdf46c57fc50
        64cb10d26c83cdf46c57fc51
        64cb112b6c83cdf46c57fc52
        64cbaca46c83cdf46c57fc53
        64cbacc46c83cdf46c57fc54
        64cbaf616c83cdf46c57fc55
        64cbb00b6c83cdf46c57fc56
        64cda54b2446bd991c4ed3c4
        64cef66b2446bd991c4ed3c5
        64cef7062446bd991c4ed3c6
        64cef8c12446bd991c4ed3c7
        64cf08aa2446bd991c4ed3c8
        64cfa8a293f43e9fb0504589
        64d089b6db2c31fb9880f4dd
        64d08b12db2c31fb9880f4de
        64d08c50db2c31fb9880f4df
        64d08f94db2c31fb9880f4e0
        64d0f88c5aaf72d7fe24f53f
        64d0fe6d5aaf72d7fe24f540
        64d102085aaf72d7fe24f541
        64d104be5aaf72d7fe24f542
        64d115705aaf72d7fe24f543
        64d1185b5aaf72d7fe24f544
        64d11bbe5aaf72d7fe24f545
        64d1af1e5aaf72d7fe24f546
        64d1b0055aaf72d7fe24f547
        64d1b18e5aaf72d7fe24f548
        64d1b36e5aaf72d7fe24f549
        64d245905aaf72d7fe24f54a
        64d246065aaf72d7fe24f54b
        64d265a85aaf72d7fe24f54c
        64d392de5aaf72d7fe24f54d
        64d396315aaf72d7fe24f54e
        64d443205aaf72d7fe24f54f
        64d458a0110e894cb96c268b
        64d46493110e894cb96c268c
        64d48faf110e894cb96c268d
        64d49056110e894cb96c268e
        64d49561110e894cb96c2690
        64d5086553f0d49edb9f1be9
        64d5c58053f0d49edb9f1bea
        64d5dc5c53f0d49edb9f1beb
        64d6226550b63e9374746ca4
        64d628a650b63e9374746ca5
        64d62ec550b63e9374746ca6
        64d79ad811e8c106b47e7bc6
        64d7c4b811e8c106b47e7bc7
        64d8813f250e687d57015d27
        64da51a1250e687d57015d28
        64da52c1250e687d57015d29
        64da554e250e687d57015d2a
        64da55f7250e687d57015d2b
        64da5817250e687d57015d2c
        64da58b3250e687d57015d2d
        64db643e250e687d57015d2e
        64db6ecd250e687d57015d2f
        64dccfeb7021949cb9ab9fb1
        64dcd20f7021949cb9ab9fb2
        64dcd3be7021949cb9ab9fb3
        64dcd5587021949cb9ab9fb4
        64dcd5e17021949cb9ab9fb5
        64dcd7027021949cb9ab9fb6
        64dcd7dc7021949cb9ab9fb7
        64dcd82a7021949cb9ab9fb8
        64de16327021949cb9ab9fb9
        64de180a7021949cb9ab9fbb
        64df32107021949cb9ab9fbc
        64df7f087021949cb9ab9fbd
        64df801f7021949cb9ab9fbe
        64df80dc7021949cb9ab9fbf
        64df86c513794a76fe0bc036
        64df87f813794a76fe0bc037
        64df88b613794a76fe0bc038
        64df895013794a76fe0bc039
        64df89d113794a76fe0bc03a
        64df8b4213794a76fe0bc03c
        64e062c7786e459700e45355
        64e067ec8c63a59fef5e3ac4
        64e068f18c63a59fef5e3ac5
        64e0ee638c63a59fef5e3ac6
        64e1710b72ae2045fa3ce7f4
        64e1a244d47bc0853843212a
        64e1a321d47bc0853843212b
        64e1ada5d47bc0853843212c
        64e2cede9ebadfb8b94a05c7
        64e34f009ebadfb8b94a05c8
        64e352709ebadfb8b94a05c9
        64e44fe9405fc22692260388
        64e57ceedba250a806f0e0c6
        64e57f4ddba250a806f0e0c7
        64e57f6ddba250a806f0e0c8
        64e5ee64ea2c3c4d2989a326
        64e5f12eea2c3c4d2989a327
        64e6bb3cc83b453f63fbbe84
        64e6bcc9c83b453f63fbbe85
        64e6befcc83b453f63fbbe86
        64e744bbc83b453f63fbbe87
        64e7478cc83b453f63fbbe88
        64e85e5cc83b453f63fbbe89
        64e97f5dc83b453f63fbbe8a
        64eac3f2c83b453f63fbbe8b
        64eaeceba4085f95fe537425
        64eafd74a4085f95fe537426
        64ebe1f0a4085f95fe537427
        64ec8b5aef49cbc891c5f419
        64ec8d2fef49cbc891c5f41a
        64ed9113ef49cbc891c5f41b
        64ed92ceef49cbc891c5f41c
        64ed940fef49cbc891c5f41d
        64ed95ecef49cbc891c5f41e
        64ede18def49cbc891c5f41f
        64ede598ef49cbc891c5f420
        64ede7c0ef49cbc891c5f421
        64ede928ef49cbc891c5f422
        64ede95cef49cbc891c5f423
        64ef1c33ef49cbc891c5f424
        64ef1cf5ef49cbc891c5f425
        64ef1f97ef49cbc891c5f426
        64f00a48ef49cbc891c5f427
        64f050c77196b4eb039ac098
        64f0a4aa7196b4eb039ac099
        64f196f17196b4eb039ac09c
        64f198567196b4eb039ac09d
        64f198ed7196b4eb039ac09e
        64f1e7bd7196b4eb039ac09f
        64f1ec047196b4eb039ac0a0
        64f1f01f7196b4eb039ac0a1
        64f2052c7196b4eb039ac0a2
        64f205ef7196b4eb039ac0a3
        64f27211f83111e918fc997e
        64f2d84af83111e918fc997f
        64f2db93f83111e918fc9980
        64f3eac8583f270265859539
        64f43cd606d0d2521b093622
        64f497d306d0d2521b093623
        64f4b65b06d0d2521b093624
        64f567c306d0d2521b093625
        64f56cad06d0d2521b093626
        64f5b4f206d0d2521b093627
        64f5ceed06d0d2521b093628
        64f5d16606d0d2521b093629
        64f5dc5a06d0d2521b09362a
        64f871f59e474ec75432280d
        64f877b49e474ec75432280e
        64f878d39e474ec75432280f
        64f87ba09e474ec754322810
        64fb031a12a1eca080ae0b7a
        64fb32fe12a1eca080ae0b7c
        64fcacab5754872e6aaff7c6
        64fdd0421ab1ddbdcd94e6e9
        650000561ab1ddbdcd94e6ea
        650000771ab1ddbdcd94e6eb
        6504157ad8bdca356ab99560
        650415ded8bdca356ab99561
        6505204d75b370e34a25ca7f
        65054272b704b49b5ecd5da8
        6505438ab704b49b5ecd5da9
        650543ffb704b49b5ecd5daa
        65066964a45ed006d6d425a6
        6506698ba45ed006d6d425a7
        650872af7089e7dd5ebe1fe6
        6509b514a077f6f494890d6a
        650c48cb5bb04ee83569a715
        650c49a45bb04ee83569a716
        650d008b11cc7c95ed1e01dd
        650e657102cf3cf0d5b8a1fa
        650edf61b08486f96e067c7a
        650fb3d2b08486f96e067c7b
        650fb4bdb08486f96e067c7c
        650fd4429ccf8f2d16cbf23e
        650fe2799ccf8f2d16cbf23f
        65101d6e2a91e4fd3a9b3263
        65101ddf2a91e4fd3a9b3264
        6514e89bf20a7a72bff3d9d9
        6517c52f18eea6522c905220
        6519f45718eea6522c905221
        6519f57b18eea6522c905222
        6519f71918eea6522c905223
        651bf33218eea6522c905224
        6520157b18eea6522c905225
        65267a9ab9c012ad76bf91f7
        65267afcb9c012ad76bf91f8
        65267b4fb9c012ad76bf91f9
        65267c79b9c012ad76bf91fa
        6529f898b9c012ad76bf91fb
        6532a5c694eac817d6b67456
        6532a7b594eac817d6b67457
        6533019194eac817d6b67458
        653524bb94eac817d6b6745a
        653526f994eac817d6b6745b
        6536586698a5ef4998e3f043
        6536599e98a5ef4998e3f044
        653a474e2d6ff9271e38915c
        653a4a112d6ff9271e38915d
        653a4d752d6ff9271e38915e
        653bccc8e4e5e6a8f626cc20
        653c1778e4e5e6a8f626cc21
        653d5bdae4e5e6a8f626cc22
        653d5d52e4e5e6a8f626cc23
        653da2dae4e5e6a8f626cc24
        65402417e4e5e6a8f626cc25
        65408c24e4e5e6a8f626cc27
        65414c90e4e5e6a8f626cc28
        6544d546e4e5e6a8f626cc29
        6545cb86e4e5e6a8f626cc2a
        654843ae63d9103225fcf930
        654a481763d9103225fcf931
        654b144863d9103225fcf932
        654e221d5f0e797d68ebba57
        654e690f5f0e797d68ebba58
        65505a055f0e797d68ebba59
        65505aa45f0e797d68ebba5a
        6552a1c8f9854aa367ffa6c5
        6552a2d9f9854aa367ffa6c6
        6552a3dff9854aa367ffa6c7
        6552a48af9854aa367ffa6c8
        65536543f9854aa367ffa6c9
        655f191502d07691dfd3f330
        655f19d702d07691dfd3f331
        6561a8782dd88d765a8ae401
        6563583f2b32129238b91331
        6565b462c771f40b76f76d1e
        6569502fd92336c2891b651d
        6572f7bdd92336c2891b651e
        6572f7e3d92336c2891b651f
        65745c7ad92336c2891b6520
        65745f77d92336c2891b6521
        6575e400d92336c2891b6522
        65772bb5d92336c2891b6523
        65799d2fd92336c2891b6525
        657b1c8ed92336c2891b6526
        657dae5dd92336c2891b6527
        658072e7d92336c2891b6528
        6581ba49d92336c2891b6529
        6581baf6d92336c2891b652a
        6581bd50d92336c2891b652b
        6583f4fcd92336c2891b652c
        65843949d92336c2891b652d
        6585b62b5d5e3179bf5b3728
        65884ebed677a0140255eea5
        658e63cd366d318cf03a6658
        65aa9e21366d318cf03a6659
        65abba182fbde2e079f30e97
        65ad0eb42fbde2e079f30e98
        65bcd78c7ca8946035cc5717
        65c267c37ca8946035cc5718
        65c61ddf7ca8946035cc5719
        65c6200d7ca8946035cc571a
        65c835507ca8946035cc571b
        65ca23247ca8946035cc571c
        65ca252c7ca8946035cc571d
        65cb71777ca8946035cc571e
        65cb790b7ca8946035cc571f
        65cb79cb7ca8946035cc5720
        65cb83587ca8946035cc5721
        65cb84747ca8946035cc5722
        65d09a164d0a14b1f9e05879
        65d0d4684d0a14b1f9e0587b
        65d5de734d0a14b1f9e0587f
        65d5deb54d0a14b1f9e05880
        65d9afe94d0a14b1f9e05883
        65e06f6ce853162430360a46
        65e9e44d3804a0d325307293
        65f17f4b062c95790ffa01c5
        65f9a714062c95790ffa01c6
        66019ee8062c95790ffa01c7
        660519d2062c95790ffa01c8
        66051a49062c95790ffa01c9
        660e86d3062c95790ffa01ca
        660ecce0062c95790ffa01cb
        660ece3e062c95790ffa01cc
        660eda1c062c95790ffa01cd
        660edc24062c95790ffa01ce
        660edc41062c95790ffa01cf
        660edd3d062c95790ffa01d0
        660ee49b062c95790ffa01d1
        660ee501062c95790ffa01d2
        660fc9ae062c95790ffa01d3
        660fe339062c95790ffa01d4
        660fe3a2062c95790ffa01d5
        6611717cab1b3d08c0ce2aa0
        66117296ab1b3d08c0ce2aa1
        661172a8ab1b3d08c0ce2aa2
        6611f512ab1b3d08c0ce2aa3
        6611f523ab1b3d08c0ce2aa4
        6611f59aab1b3d08c0ce2aa5
        6612d12aab1b3d08c0ce2aa6
        66180e13ab1b3d08c0ce2aa7
        661949d4ab1b3d08c0ce2aa8
        66194bbfab1b3d08c0ce2aa9
        66194ddfab1b3d08c0ce2aaa
        661950e3ab1b3d08c0ce2aab
        66235f4e33b5405c25c689ff
        66235fc833b5405c25c68a00
        66268a7333b5405c25c68a01
        66268ab633b5405c25c68a02
        662a7ef733b5405c25c68a03
        662e75de33b5405c25c68a04
        6635102f33b5405c25c68a05
        665205a4e7e30c11928b76e1
        6659d089e7e30c11928b76e2
        665ae9bbe7e30c11928b76e3
        665b671be7e30c11928b76e4
        665b6736e7e30c11928b76e5
        665df681e7e30c11928b76e6
        665f1757e7e30c11928b76e7
        66711c62e7e30c11928b76e8
        66711cd9e7e30c11928b76e9
        66711deae7e30c11928b76ea
        66797919e7e30c11928b76eb
        66797b6ae7e30c11928b76ec
        66797ddae7e30c11928b76ed
        66797f06e7e30c11928b76ee
        66797f15e7e30c11928b76ef
        667bf417e7e30c11928b76f0
        667f7659e7e30c11928b76f1
        668568eee7e30c11928b76f2
        6685693be7e30c11928b76f3
        66856a01e7e30c11928b76f4
        66856c0ce7e30c11928b76f5
        669bdc57e7e30c11928b76f6
        669bdcf0e7e30c11928b76f7
        66a09893e7e30c11928b76f8
        66ab7b4296790598c3407219
        66ab7cec96790598c340721b
        66ab7e4d96790598c340721c
        66b25b9096790598c340721d
        66b25bbb96790598c340721e
        66b4c19296790598c340721f
        66b9ef9f8fe855a49bfabf0c
        66b9f1338fe855a49bfabf0d
        66cdb20c4045150fc0719439
        66cdb2204045150fc071943a
        66cdb2e14045150fc071943b
        66cdb3124045150fc071943c
        66cdb3914045150fc071943d
        66cdb3eb4045150fc071943e
        66cee9f1a1dc5e68d69e3637
        66ceea33a1dc5e68d69e3638
        66ceea79a1dc5e68d69e3639
        66ceeb16a1dc5e68d69e363a
        66ceeb62a1dc5e68d69e363b
        66ceebb4a1dc5e68d69e363c
        66ceebdaa1dc5e68d69e363d
        66cf3932a1dc5e68d69e363e
        66cf3971a1dc5e68d69e363f
        66cf39a2a1dc5e68d69e3640
        66cf39d1a1dc5e68d69e3641
        66d1d1e6b9644fc052b8dc0b
        66d1d216b9644fc052b8dc0c
        66d1d240b9644fc052b8dc0d
        66d1d271b9644fc052b8dc0e
        66d1d298b9644fc052b8dc0f
        66d1d2b9b9644fc052b8dc10
        66d1d2d9b9644fc052b8dc11
        66d3ede2b9644fc052b8dc12
        66d3ee0fb9644fc052b8dc13
        66d3ee7bb9644fc052b8dc14
        66d3eed0b9644fc052b8dc15
        66d5b156b9644fc052b8dc16
        66d5b16eb9644fc052b8dc17
        66d5b1b3b9644fc052b8dc18
        66d5b1d0b9644fc052b8dc19
        66d5b214b9644fc052b8dc1a
        66d5b26fb9644fc052b8dc1b
        66d5b294b9644fc052b8dc1c
        66d5b2cab9644fc052b8dc1d
        66d6ebcdb9644fc052b8dc1e
        66d6ec7eb9644fc052b8dc1f
        66d6ecbab9644fc052b8dc20
        66d6ecf7b9644fc052b8dc21
        66d6ed24b9644fc052b8dc22
        66d6ed62b9644fc052b8dc23
        66d6ed8cb9644fc052b8dc24
        66d6edd2b9644fc052b8dc25
        66d6ee08b9644fc052b8dc26
        66d6ee86b9644fc052b8dc27
        66d6ef76b9644fc052b8dc28
        66d9abd8b9644fc052b8dc29
        66dc4337b9644fc052b8dc2a
        66dc4388b9644fc052b8dc2b
        66dc67d5b9644fc052b8dc2c
        66dc6958b9644fc052b8dc2d
        66dc6fba98967094abea5295
        66dc73b0e8981c25c181c9c2
        66dd1a2be8981c25c181c9c3
        66e8f4fbe8981c25c181c9c8
        66e95481e8981c25c181c9cb
        66eadf90e8981c25c181c9cc
        66eadff3e8981c25c181c9cd
        66eae00ce8981c25c181c9ce
        66fd6ba40932eb0782f3e0c8
        66fd6cd40932eb0782f3e0c9
        670929c90932eb0782f3e0cd
        67092b270932eb0782f3e0ce
        670932690932eb0782f3e0cf
        670ab5930932eb0782f3e0d0
        670fee530932eb0782f3e0d3
        67131c5a0932eb0782f3e0d5
        67131d350932eb0782f3e0d6
        671328330932eb0782f3e0d7
        6717c6120932eb0782f3e0d8
        671916250932eb0782f3e0d9
        671a1f9b0932eb0782f3e0da
        671a1fc10932eb0782f3e0db
        67234b5a0932eb0782f3e0dc
        67264c4a0932eb0782f3e0dd
        67264e1a0932eb0782f3e0de
        67264feb0932eb0782f3e0df
        67453ad535965728fc10bbd5
        6754670a152f22bcb6f23dc7
        67553ee5152f22bcb6f23dc8
        675bdf0b95002c47e987f332
        6766d47f64e965da71e0e23d
        6766d5c364e965da71e0e23e
        6766d7d564e965da71e0e23f
        6766d9a864e965da71e0e240
        6772a2f23c4d0d73e8b6461c
        6772a4133c4d0d73e8b6461d
        6772a5003c4d0d73e8b6461e
        6772a52d3c4d0d73e8b6461f
        677551353c4d0d73e8b64620
        6775526b3c4d0d73e8b64621
        6775533e3c4d0d73e8b64622
        6775539d3c4d0d73e8b64623
        6775555a3c4d0d73e8b64624
        6775579a3c4d0d73e8b64625
        678234933c4d0d73e8b64626
        678234d73c4d0d73e8b64627
        6782358f3c4d0d73e8b64628
        67982b019b7a27296b2ef2ff
        679ce10c24f815546f60a95c
        67a0a4d824f815546f60a95d
        67a0a61724f815546f60a95e
        67af2d8b24f815546f60a95f
        67af2dae24f815546f60a960
        67af2e3a24f815546f60a961
        67af2e7c24f815546f60a962
        67af2fe524f815546f60a963
        67af2ff424f815546f60a964
        67af316624f815546f60a965
        67af326f24f815546f60a966
        67b6123e24f815546f60a968
        67b61a2124f815546f60a969
        67bbc9f724f815546f60a96a
        67bcc9e4abae89b678a25c89
        67dee52fabae89b678a25c8a
        67dee663abae89b678a25c8b
        67e6acc8abae89b678a25c8d
        67e6ad24abae89b678a25c8e
        67e6ad69abae89b678a25c8f
        67e6ae21abae89b678a25c90
        67e6b340abae89b678a25c91
        67e6b3fdabae89b678a25c92
        67ef4c74abae89b678a25c93
        67f151a2abae89b678a25c96
        67f3cd37abae89b678a25c97
        67f3d008abae89b678a25c98
        67fd277dabae89b678a25c99
        67fd283babae89b678a25c9a
        6808f125a0e33e9a9813ad05
        680ed267a0e33e9a9813ad06
        680ed2baa0e33e9a9813ad07
        680ed2f6a0e33e9a9813ad08
        680ed331a0e33e9a9813ad09
        680ed5cea0e33e9a9813ad0a
        681204a4a0e33e9a9813ad0b
        68163ebf53b3a66a31bd0377
        682b2a27623c4b2f9976d166
        682b2a69623c4b2f9976d167
        682b2ad3623c4b2f9976d168
        682b2c32623c4b2f9976d169
        682b2c4c623c4b2f9976d16a
        682b2c78623c4b2f9976d16b
        682b2cb9623c4b2f9976d16c
        683c65a208e3d3b12d3803d1
        683cd7d708e3d3b12d3803d2
        683cd7f108e3d3b12d3803d3
        683cd81508e3d3b12d3803d4
        6844610108e3d3b12d3803ff
        6844611408e3d3b12d380400
        6844614108e3d3b12d380401
        6844645208e3d3b12d380402
        6844647b08e3d3b12d380403
        6845694608e3d3b12d380405
        684641acf8879759774dcbf3
        684c7b54f8879759774dcbf4
        68682d3d40246338732b435f
        68682e9940246338732b4360
        68682f2640246338732b4361
        687197bff944da3391032dcc
        68719973f944da3391032dcd
        68719bf0f944da3391032dce
        687b8b5774a49725b7aaa0c0
        687b8bc974a49725b7aaa0c1
        687b8bf474a49725b7aaa0c2
        687b8c1274a49725b7aaa0c3
        687b8c5274a49725b7aaa0c4
        6883c87e74a49725b7aaa0c5
        6883c8ba74a49725b7aaa0c6
        688df6dabb7d23b38231fc0e
        68a097dd71a354b4863276c2
        68a0980c71a354b4863276c3
        68a098b071a354b4863276c4
        68a0992471a354b4863276c5
        68a0998671a354b4863276c6
        68a09a7071a354b4863276c7
        68a09b9171a354b4863276c8
        68a09cbc71a354b4863276c9
        68a8c466c7cf3791aa9028e1
        68b2e693b302dc5fde751e5e
        68b2e6c0b302dc5fde751e5f
        68bc64ac6ad34d609e87843a
        68bc65096ad34d609e87843b
        68c577eff9a418ea3b4b0196
        68c57828f9a418ea3b4b0197
        68e008375ddab6f21778bbaf
        68e00ac85ddab6f21778bbb0
        68e0d1305ddab6f21778bbb1
        68e0e2845ddab6f21778bbb2
        68ea2160c2b440326ceec7b4
        68ea21c0c2b440326ceec7b5
        68ea2209c2b440326ceec7b6
        68ea2250c2b440326ceec7b7
        68ea22bcc2b440326ceec7b8
        68f27cac84e2f0b23e5c0162
        68f27e5f84e2f0b23e5c0163
        68f28ec284e2f0b23e5c0164
        68fbbc0a84e2f0b23e5c0166
        68fbbc3384e2f0b23e5c0167
        690e3cc397da5e8391352484
        690e51ea97da5e8391352485
        690e523d97da5e8391352486
        690e837e97da5e8391352487
        69175bda97da5e8391352488
        693323a297da5e839135248b
        69340fe24f9018125d13c78c
        693410934f9018125d13c78d
        6934477a4f9018125d13c78e
        693c5bcbdd8870be9ddcd252
        693c5c3bdd8870be9ddcd253
        693d4eb1dd8870be9ddcd256
        69426c3d0e2d3da220d65741
        6945980b0e2d3da220d6585c
        694598b30e2d3da220d6585d
        694599310e2d3da220d6585e
        694599d10e2d3da220d6585f
        694599f20e2d3da220d65860
        694d79040e2d3da220d659be
        694d7d800e2d3da220d659c0
        694eb61d0e2d3da220d65a0d
        694eb64a0e2d3da220d65a0e
        694eb66e0e2d3da220d65a0f
        696141a40e2d3da220d65d97
        696144320e2d3da220d65d99
        696144b40e2d3da220d65d9a
        6961471e0e2d3da220d65d9d
        696168850e2d3da220d65da8
        696a63ba0e2d3da220d65f42
        696a63cc0e2d3da220d65f43
        69739c91fc680d64e0e861b2
        69861198fc680d64e0e864d9
        698611b1fc680d64e0e864da
        698f4b8ffc680d64e0e86711
        698f4ba1fc680d64e0e86712
        698f4bb9fc680d64e0e86713
        699885d8fc680d64e0e8680f
        69a1f5dffc680d64e0e868e1
        69a33145fc680d64e0e86922
        69a3314efc680d64e0e86923
        69a33154fc680d64e0e86924
        69a33185fc680d64e0e86925
        69a3319ffc680d64e0e86926
        69a331a8fc680d64e0e86927
        69a331c4fc680d64e0e86928
        69a331d1fc680d64e0e86929
        69a331e3fc680d64e0e8692a
        69a33698fc680d64e0e8692d
        69ac6ac1fc680d64e0e86a90
        69b42881fc680d64e0e86b16
        69b44a25fc680d64e0e86b18
        69b537d5fc680d64e0e86b1c
        69b53a46fc680d64e0e86b1e
        69bd6577cd7e6c4941e2a50e
        69bd6af0cd7e6c4941e2a510
        69c69bfad677162ac1d6e720
        69c69c1ad677162ac1d6e721
        69cfd82ad677162ac1d6e7c8
        69d05b21d677162ac1d6e7c9
        69d05b2ad677162ac1d6e7ca
        69d05b4ed677162ac1d6e7cb
        69d06f8bd677162ac1d6e7cf
        69d07034d677162ac1d6e7d0
        69d070ccd677162ac1d6e7d1
        69d13ec0d677162ac1d6e81a
        69e2552e16fd259b9b8c77e8
        69ebe1b141eb96d506308cc2
        69f4c80941eb96d506308d8a
        69f4c86e41eb96d506308d8b
        69f4c89d41eb96d506308d8c
        69ffc91141eb96d506308eb9
        6a10880b41eb96d50630903f
        6a10885f41eb96d506309040
        6a1088ae41eb96d506309041
        6a10897041eb96d506309042
        6a1089bb41eb96d506309043
        6a1271ac41eb96d506309074
        6a19b8fa41eb96d50630911e
        6a19f17841eb96d50630911f
        6a1b0e8841eb96d506309141
        6a22ebf641eb96d5063091cc
        6a24cdae41eb96d5063091f0
        6a2c210241eb96d506309283
        6a2da97241eb96d5063092b2
        6a371dec41eb96d5063095de
        6a371e1141eb96d5063095df
        6a371e2e41eb96d5063095e0
        6a3720b741eb96d5063095e1
        6a37210a41eb96d5063095e2
        6a3e98c441eb96d50630970f
        6a3ebb9641eb96d506309710
        6a3fd98c41eb96d50630973f
        6a47d2ae41eb96d50630982b
        6a47d34b41eb96d50630982d
        6a47d38941eb96d50630982e
        6a47d3ce41eb96d50630982f
        6a47fa5c41eb96d506309830
        6a510c8741eb96d50630991c
        6a510efe41eb96d50630991d
        6a510f2b41eb96d50630991e
        6a5bb38c41eb96d506309a52
        6a5bb3a941eb96d506309a53
        6a5fbd5241eb96d506309ade
        6a63db4641eb96d506309b82
        6a63db7f41eb96d506309b83
        6a75fe0b41eb96d50630a006
        6a75fe6041eb96d50630a007
        6a7f786141eb96d50630a1e2
        6a7f78d241eb96d50630a1e3
        6a88b6d727f127cc0e890e03
        6a88b6e827f127cc0e890e04
        6a930fc027f127cc0e891065
        6a930fe527f127cc0e891066
        6a93106927f127cc0e891067
        6a93109227f127cc0e891068
        6a9310f227f127cc0e891069
        6a93111527f127cc0e89106a
        6a93116727f127cc0e89106b
        6a9311d927f127cc0e89106c
        6a93124427f127cc0e89106d
        6a93128227f127cc0e89106e
        6a9adefb27f127cc0e89119f
        6aad15af27f127cc0e8913e2
        6aad15eb27f127cc0e8913e3
        6aad732b27f127cc0e89140a
        6aae212027f127cc0e89140b
        6aae214327f127cc0e89140c
        6aae215727f127cc0e89140d
        6ab600e727f127cc0e8914fa
        6ac13c1e27f127cc0e891679
        6ac1475927f127cc0e89167c
        6ac15dd727f127cc0e89167d
        6ac161df27f127cc0e89167e
        6ac90a5827f127cc0e89171d
        6ac90af127f127cc0e89171e
        6ac90b8027f127cc0e891720
        6ac90bd227f127cc0e891721
        6ac9170e27f127cc0e891722
        6ad23ff527f127cc0e89191d
        6ad2403427f127cc0e89191e
        6ad2408427f127cc0e89191f
        6ad2483e27f127cc0e891920
    ]],
    petwear = [[
        65d9b702412a333b3bd41390
        65d9bc6f412a333b3bd41397
        65d9bc84412a333b3bd41398
        65d9c334412a333b3bd41399
        66f964600932eb0782f3e0c6
        66f9649b0932eb0782f3e0c7
        67028ad50932eb0782f3e0ca
        67028b0a0932eb0782f3e0cb
        678e6c7a3cdc9ccd52f98847
        67b4ea6524f815546f60a967
        68163eee53b3a66a31bd0378
        681b729edf6b075db726f0b9
        681b7329df6b075db726f0ba
        681b739adf6b075db726f0bc
        681b7442df6b075db726f0bd
        681b756adf6b075db726f0be
        681b7661df6b075db726f0bf
        681b7ef6df6b075db726f0c0
        681c72e1df6b075db726f0c1
        681c7398df6b075db726f0c5
        681c73a4df6b075db726f0c6
        681ca779e86a204e8bb964a8
        68207ac5e86a204e8bb964ad
        68207af2e86a204e8bb964ae
        6822a2da623c4b2f9976d159
        6822aaf9623c4b2f9976d15b
        6822ab0c623c4b2f9976d15c
        6822ab45623c4b2f9976d15f
        683c382c08e3d3b12d3803ce
        683c388108e3d3b12d3803cf
        683dde4c08e3d3b12d3803e8
        683fad5408e3d3b12d3803e9
        683faedc08e3d3b12d3803ea
        683fafed08e3d3b12d3803eb
        683fb1f608e3d3b12d3803ed
        684186c808e3d3b12d3803ee
        684186d708e3d3b12d3803ef
        6841874708e3d3b12d3803f0
        6841877808e3d3b12d3803f1
        684187f508e3d3b12d3803f2
        684188b708e3d3b12d3803f3
        6841893408e3d3b12d3803f4
        684189ed08e3d3b12d3803f5
        6842ff2708e3d3b12d3803f7
        6842ff7108e3d3b12d3803f8
        6843035908e3d3b12d3803f9
        684d4e8ff8879759774dcbf9
        684d4eadf8879759774dcbfa
        684d4ee6f8879759774dcbfc
        684d4f01f8879759774dcbfd
        684d4f57f8879759774dcbfe
        684d890cf8879759774dcc06
        684d8f39f8879759774dcc0d
        684d9049f8879759774dcc10
        684d915af8879759774dcc11
        684d91edf8879759774dcc13
        684d92b8f8879759774dcc14
        684f10e6f8879759774dcc25
        684f1156f8879759774dcc26
        684ff7f9f8879759774dcc30
        685072c8f8879759774dcc32
        685072d2f8879759774dcc33
        6851b238f8879759774dcc3a
        6851b244f8879759774dcc3b
        6858bc54f8879759774dcc47
        6858bc61f8879759774dcc48
        6858c1ddf8879759774dcc4a
        6858c2abf8879759774dcc50
        6858c7dbf8879759774dcc53
        6858c894f8879759774dcc55
        6858c89df8879759774dcc56
        6858c967f8879759774dcc57
        6858ca35f8879759774dcc59
        68599cf4f8879759774dcc5c
        685cbf87f8879759774dcc64
        685cbf8cf8879759774dcc65
        685cc00df8879759774dcc66
        685cc06af8879759774dcc67
        685cc0c1f8879759774dcc68
        685cfa54f8879759774dcc69
        685cfa5af8879759774dcc6a
        685cfab9f8879759774dcc6b
        685cfac0f8879759774dcc6c
        685f2b81d9913f89a9a6df6e
        685f2e7dd9913f89a9a6df70
        685f331fd9913f89a9a6df71
        685f33b0d9913f89a9a6df72
        6867c1d1d9913f89a9a6df77
        689e16376c38d5e9f6f13702
        689e17876c38d5e9f6f13703
        689e18b36c38d5e9f6f13704
        689e5d7a6c38d5e9f6f1370d
        689ef1926c38d5e9f6f13715
        68a224c1c7cf3791aa9028dc
        68a22567c7cf3791aa9028dd
        68a225c0c7cf3791aa9028de
        68acb25c0a3094ef8139ff46
        68acb3800a3094ef8139ff47
        68b0baadbf89349218f57953
        68b0bd99bf89349218f57955
        68b1ac72b302dc5fde751e5b
        68bb6334796ed0850935f29d
        68d035335ddab6f21778bb49
        68d151275ddab6f21778bb4b
        68d176e25ddab6f21778bb4f
        68d1ad1b5ddab6f21778bb54
        68d1ad6e5ddab6f21778bb55
        68d1adde5ddab6f21778bb56
        68d1ae475ddab6f21778bb58
        68d1aeac5ddab6f21778bb5a
        68d1aec25ddab6f21778bb5b
        68d1aef25ddab6f21778bb5c
        68d1af0b5ddab6f21778bb5d
        68d1afc45ddab6f21778bb60
        68d1afdb5ddab6f21778bb61
        68d1b8965ddab6f21778bb66
        68d1b90e5ddab6f21778bb67
        68d1b9455ddab6f21778bb68
        68d285b05ddab6f21778bb6b
        68d2862f5ddab6f21778bb6c
        68d286b95ddab6f21778bb6f
        68d286e75ddab6f21778bb70
        68d287245ddab6f21778bb71
        68d287865ddab6f21778bb73
        68d287b55ddab6f21778bb74
        68d287e35ddab6f21778bb75
        68d2880c5ddab6f21778bb76
        68d2889f5ddab6f21778bb79
        68d288de5ddab6f21778bb7a
        68d289115ddab6f21778bb7b
        68d2896a5ddab6f21778bb7c
        68d28a165ddab6f21778bb7e
        68d28af05ddab6f21778bb81
        68d28b335ddab6f21778bb82
        68d28b645ddab6f21778bb83
        68d28b865ddab6f21778bb84
        68d3b4b97bfdac9b0d86a623
        68d42b3c5ddab6f21778bba2
        68daa2cb5ddab6f21778bbad
        68daa2fd5ddab6f21778bbae
        68f3538a84e2f0b23e5c0165
        6918dee397da5e8391352489
        6918def097da5e839135248a
        69566f500e2d3da220d65b24
        6962a2130e2d3da220d65de9
        696aa89b0e2d3da220d65f52
        696be5b90e2d3da220d65fa1
        6976038ffc680d64e0e861fa
        697d04ddfc680d64e0e86334
        697d13fdfc680d64e0e8633b
        697d1425fc680d64e0e8633c
        697d1456fc680d64e0e8633d
        697d1487fc680d64e0e8633e
        697d2624fc680d64e0e86349
        697d264cfc680d64e0e8634a
        697d2670fc680d64e0e8634b
        697d26b0fc680d64e0e8634c
        697d2762fc680d64e0e8634d
        697d27e3fc680d64e0e8634e
        697d2836fc680d64e0e8634f
        697d287dfc680d64e0e86350
        697d290dfc680d64e0e86351
        697d29a5fc680d64e0e86353
        697d29fffc680d64e0e86354
        697d2a32fc680d64e0e86355
        69aeb4f2fc680d64e0e86ac4
        69aeb5aefc680d64e0e86ac5
        69aeb5e3fc680d64e0e86ac6
        69aeb5f0fc680d64e0e86ac7
        69de21abd677162ac1d6e9d9
        6a0af51541eb96d506308fc5
        6a0af56841eb96d506308fc6
        6a0af58e41eb96d506308fc7
        6a0af5c941eb96d506308fc8
        6a0af5f741eb96d506308fc9
        6a0af62241eb96d506308fca
        6a0af65341eb96d506308fcb
        6a3ec13341eb96d506309715
        6a3ec1da41eb96d506309716
        6a5e98a941eb96d506309ab3
        6a68f74341eb96d506309c7b
        6a68f77741eb96d506309c7c
        6a68f79841eb96d506309c7d
        6a68f7b841eb96d506309c7e
        6a68f7dc41eb96d506309c7f
        6a68fcb741eb96d506309c80
        6a68fcd941eb96d506309c81
        6a68fd0741eb96d506309c82
        6a68fd5341eb96d506309c83
        6a68fd8741eb96d506309c84
        6a68fdcc41eb96d506309c85
        6a68fe4541eb96d506309c86
        6a68feeb41eb96d506309c88
        6a68ff2741eb96d506309c89
        6a6f727041eb96d506309d88
        6a760c3241eb96d50630a009
        6a760c4841eb96d50630a00a
        6a760c6441eb96d50630a00b
        6a760cca41eb96d50630a00c
        6a760cf041eb96d50630a00d
        6a760d6941eb96d50630a00e
        6a760d9641eb96d50630a00f
        6a760db941eb96d50630a010
        6a760e0041eb96d50630a011
        6a760e4a41eb96d50630a012
        6a760e8341eb96d50630a013
        6a760eae41eb96d50630a014
        6a760f0441eb96d50630a016
        6a7f7a6141eb96d50630a1e5
        6a7f7b0b41eb96d50630a1e6
        6a7f7b7441eb96d50630a1e7
        6a7f7c4541eb96d50630a1e8
        6a7f7c9a41eb96d50630a1e9
        6a7f7cf541eb96d50630a1ea
        6a7f7e7741eb96d50630a1eb
        6a7f7eb741eb96d50630a1ec
        6a7f7f2f41eb96d50630a1ee
        6a7f7f4c41eb96d50630a1ef
        6a7f7f7141eb96d50630a1f0
        6a7f7fb641eb96d50630a1f1
        6a7f7fe041eb96d50630a1f2
        6a7f802541eb96d50630a1f3
        6aa47c1c27f127cc0e89131a
        6aa47cd727f127cc0e89131b
        6aa47d0c27f127cc0e89131c
        6aa47d4f27f127cc0e89131d
        6aa47d6c27f127cc0e89131e
        6aa47e4127f127cc0e89131f
        6aa47e5f27f127cc0e891320
        6aa47e9127f127cc0e891321
        6aa47ea927f127cc0e891322
        6aa47fb327f127cc0e891323
        6aa4815727f127cc0e891325
        6aa4818927f127cc0e891326
        6aa481c927f127cc0e891327
        6aa4820a27f127cc0e891328
        6ac137bd27f127cc0e891678
    ]],
    stickers = [[
        66f69ddc3bbcc2d89332158a
        66f6a2173bbcc2d89332158b
        66f6a2e53bbcc2d89332158c
        68281aa6623c4b2f9976d164
        68281ac4623c4b2f9976d165
        684d4e36f8879759774dcbf7
        68584491f8879759774dcc45
        6858c96cf8879759774dcc58
        685a018af8879759774dcc5e
        685a01c3f8879759774dcc5f
        685a026ff8879759774dcc60
        685a02b7f8879759774dcc61
        685a03d9f8879759774dcc63
        68a24b4bc7cf3791aa9028df
        68b1aea6b302dc5fde751e5c
        68b1af05b302dc5fde751e5d
        68efb66384e2f0b23e5c0161
        693c7465dd8870be9ddcd254
        693edeb60e2d3da220d656c6
        693edeed0e2d3da220d656c7
        693edf350e2d3da220d656c8
        693edf5b0e2d3da220d656c9
        693edf860e2d3da220d656ca
        693edfff0e2d3da220d656cb
        693ee0200e2d3da220d656cc
        693ee04e0e2d3da220d656cd
        693ee0870e2d3da220d656ce
        693ee0a90e2d3da220d656cf
        693ee0d50e2d3da220d656d0
        693ee1f10e2d3da220d656d7
        693ee20c0e2d3da220d656d8
        693ee2330e2d3da220d656d9
        693ee2790e2d3da220d656db
        693ee29b0e2d3da220d656dc
        693ee2ba0e2d3da220d656dd
        693ee2e60e2d3da220d656de
        693ee3070e2d3da220d656df
        693ee3710e2d3da220d656e2
        693ee3920e2d3da220d656e3
        693ee3b00e2d3da220d656e4
        693ee3ca0e2d3da220d656e5
        693ee4000e2d3da220d656e6
        693ee4e90e2d3da220d656e7
        693ee5020e2d3da220d656e8
        693ee5720e2d3da220d656e9
        693ee5c00e2d3da220d656ea
        693ee5fc0e2d3da220d656eb
        693ee6710e2d3da220d656ec
        693ee6c70e2d3da220d656ed
        693ee6da0e2d3da220d656ee
        693ee70c0e2d3da220d656ef
        693ee94a0e2d3da220d656f0
        693ee9610e2d3da220d656f1
        693ee99a0e2d3da220d656f2
        693efc9c0e2d3da220d656f5
        693efe180e2d3da220d656f7
        693efe5b0e2d3da220d656f8
        693eff080e2d3da220d656fb
        693eff850e2d3da220d656fc
        693efff10e2d3da220d656fd
        69c03b37cd7e6c4941e2a537
        69d4fb64d677162ac1d6e874
        69d4fc46d677162ac1d6e875
        69d4fcf4d677162ac1d6e876
        69d4fd17d677162ac1d6e877
        69d4fd39d677162ac1d6e878
        69d4fd78d677162ac1d6e879
        69d4fda8d677162ac1d6e87a
        69d4fdd9d677162ac1d6e87b
        6a3ec09441eb96d506309713
        6a68f4da41eb96d506309c79
        6ac9353127f127cc0e891723
        6ac9389627f127cc0e89172b
        6ac938b627f127cc0e89172c
        6ac9390327f127cc0e89172d
        6ac9392927f127cc0e89172e
        6ac9395627f127cc0e89172f
        6ac9397227f127cc0e891730
        6ac9399127f127cc0e891731
        6ac939d927f127cc0e891732
        6ac939f527f127cc0e891733
        6ac93a0f27f127cc0e891734
        6ac93a3e27f127cc0e891735
        6ac93a6927f127cc0e891736
        6ac93a8427f127cc0e891737
        6ac93ab127f127cc0e891738
        6ac93b0427f127cc0e891739
        6ac93b1f27f127cc0e89173a
        6ac93b4127f127cc0e89173b
        6ac93b5727f127cc0e89173c
        6ac93ba727f127cc0e89173d
        6ac93bbf27f127cc0e89173e
        6ac93bda27f127cc0e89173f
        6ac93bf127f127cc0e891740
        6ac93c3427f127cc0e891741
        6ac93c4c27f127cc0e891742
        6ac93c9927f127cc0e891743
        6ac93cb427f127cc0e891744
        6ac93ccc27f127cc0e891745
        6ac93ce527f127cc0e891746
        6ac93cfb27f127cc0e891747
        6ac93d1927f127cc0e891748
        6ac93d3827f127cc0e891749
        6ac93de127f127cc0e89174a
        6ac93e1a27f127cc0e89174b
        6ac93e6427f127cc0e89174c
        6ac941eb27f127cc0e89174d
        6ac9420927f127cc0e89174e
    ]],
    strollers = [[
        65782628d92336c2891b6524
        65cf91da7ca8946035cc5727
        65cf930e7ca8946035cc5728
        65cf94587ca8946035cc5729
        65cf991e7ca8946035cc572a
        681f01a1e86a204e8bb964ac
        6822a2e7623c4b2f9976d15a
        6822ab21623c4b2f9976d15d
        6822ab31623c4b2f9976d15e
        6822ab67623c4b2f9976d160
        6822ab76623c4b2f9976d161
        6822aba7623c4b2f9976d162
        68281a61623c4b2f9976d163
        683fb0e108e3d3b12d3803ec
        684d4e5df8879759774dcbf8
        684d8ba0f8879759774dcc09
        684d8feef8879759774dcc0e
        6851af94f8879759774dcc38
        6851b355f8879759774dcc3c
        6851b426f8879759774dcc3d
        6858bbadf8879759774dcc46
        688b9e30bb7d23b38231fc0c
        688b9e3dbb7d23b38231fc0d
        689e5e3f6c38d5e9f6f1370e
        68a030636c38d5e9f6f13717
        68a3a663c7cf3791aa9028e0
        68bf1638f9a418ea3b4b0191
        68d178a65ddab6f21778bb50
        68d17a005ddab6f21778bb51
        68d181085ddab6f21778bb52
        68d28ba85ddab6f21778bb85
        68d2cbf45ddab6f21778bb88
        6aa483ac27f127cc0e89132b
        6aa4841627f127cc0e89132c
        6aa4845827f127cc0e89132d
        6aca205627f127cc0e891789
        6aca207c27f127cc0e89178a
        6aca20b427f127cc0e89178b
        6aca20e427f127cc0e89178c
        6aca211627f127cc0e89178d
        6aca216b27f127cc0e89178e
        6aca219227f127cc0e89178f
        6aca21b127f127cc0e891790
        6aca21d627f127cc0e891791
        6aca21f627f127cc0e891792
        6aca227f27f127cc0e891793
        6aca22a727f127cc0e891794
        6aca22df27f127cc0e891795
        6aca230527f127cc0e891796
        6aca232d27f127cc0e891797
        6aca235627f127cc0e891798
        6aca237527f127cc0e891799
        6aca239d27f127cc0e89179a
        6aca240727f127cc0e89179b
        6aca24a627f127cc0e89179c
        6aca24c627f127cc0e89179d
        6aca24e527f127cc0e89179e
        6aca250c27f127cc0e89179f
        6aca253727f127cc0e8917a0
        6aca25d227f127cc0e8917a1
        6aca25f427f127cc0e8917a2
        6aca262927f127cc0e8917a3
        6aca265e27f127cc0e8917a4
        6aca267b27f127cc0e8917a5
        6aca269c27f127cc0e8917a6
        6aca26bf27f127cc0e8917a7
        6aca26dd27f127cc0e8917a8
        6aca270227f127cc0e8917a9
        6aca272e27f127cc0e8917aa
        6aca275027f127cc0e8917ab
        6aca277927f127cc0e8917ac
        6aca27c027f127cc0e8917ad
        6aca27e627f127cc0e8917ae
        6aca280b27f127cc0e8917af
        6aca282627f127cc0e8917b0
        6aca285027f127cc0e8917b1
    ]],
    toys = [[
        64d44aaf110e894cb96c2689
        64d44b63110e894cb96c268a
        64d5056c53f0d49edb9f1be7
        64d5058953f0d49edb9f1be8
        64d726ca11e8c106b47e7bc5
        6588f785d677a0140255eea7
        65895ce1d677a0140255eeaa
        65d8b95a4d0a14b1f9e05881
        65d8bd004d0a14b1f9e05882
        66b85ae396790598c3407220
        681b735ddf6b075db726f0bb
        681c7376df6b075db726f0c4
        681ca7b5e86a204e8bb964aa
        683dde3d08e3d3b12d3803e7
        684d4d29f8879759774dcbf5
        684d4e16f8879759774dcbf6
        684d4ec5f8879759774dcbfb
        684d8435f8879759774dcbff
        684d850df8879759774dcc00
        684d87bef8879759774dcc01
        684d88a3f8879759774dcc05
        684d9037f8879759774dcc0f
        684d93e3f8879759774dcc15
        684d9495f8879759774dcc16
        684e1544f8879759774dcc17
        684e154ff8879759774dcc18
        684e15a3f8879759774dcc19
        684e1600f8879759774dcc1a
        684e1628f8879759774dcc1b
        684e1901f8879759774dcc1f
        68507568f8879759774dcc34
        6850756df8879759774dcc35
        6851aefbf8879759774dcc37
        6851b10df8879759774dcc39
        685314a2f8879759774dcc3f
        685314aef8879759774dcc40
        685314def8879759774dcc41
        6853150ff8879759774dcc42
        6853151ef8879759774dcc43
        68531539f8879759774dcc44
        6858bccaf8879759774dcc49
        6858c1e2f8879759774dcc4b
        6858c1e8f8879759774dcc4c
        6858c327f8879759774dcc51
        6858c41cf8879759774dcc52
        6858c7e0f8879759774dcc54
        6858cbadf8879759774dcc5a
        689e5acf6c38d5e9f6f1370b
        689e61276c38d5e9f6f13712
        689e95cd2eb5b0faad552ca0
        68a10dc200b7a7359e9342bd
        68a10e0300b7a7359e9342be
        68a10e2e00b7a7359e9342bf
        68a10e6100b7a7359e9342c0
        68a10efa00b7a7359e9342c1
        68a1104400b7a7359e9342c2
        68a1116b00b7a7359e9342c3
        68a1120300b7a7359e9342c4
        68a114f200b7a7359e9342c6
        68b0bb89bf89349218f57954
        68cdadb05ddab6f21778bb42
        68cdb7d15ddab6f21778bb43
        68cdb8315ddab6f21778bb44
        68cdb8a05ddab6f21778bb45
        68cdb8f35ddab6f21778bb46
        68cdb9375ddab6f21778bb47
        68cdb97d5ddab6f21778bb48
        68d1b7d05ddab6f21778bb63
        68d287525ddab6f21778bb72
        68d288675ddab6f21778bb78
        68d28ce75ddab6f21778bb86
        68d28f635ddab6f21778bb87
        68ea2404c2b440326ceec7b9
        68fd0b8997da5e8391352481
        68fd0cab97da5e8391352483
        693839ea4f9018125d13c78f
        69383a214f9018125d13c790
        693c4777dd8870be9ddcd251
        696aa3e10e2d3da220d65f50
        697d1beefc680d64e0e86343
        69b53bccfc680d64e0e86b1f
        69be50f2cd7e6c4941e2a518
        6a3ec00a41eb96d506309711
        6a3ec06041eb96d506309712
        6aa480d727f127cc0e891324
        6aa482d727f127cc0e891329
        6aa4832a27f127cc0e89132a
        6abe497d27f127cc0e891608
        6abe4a1b27f127cc0e891609
        6abe4a6627f127cc0e89160a
        6abe4aa027f127cc0e89160b
        6abe4adb27f127cc0e89160c
        6ac4fc0c27f127cc0e8916c0
        6aca124b27f127cc0e891755
        6aca136827f127cc0e891756
        6aca13ae27f127cc0e891757
        6aca13ec27f127cc0e891758
        6aca142627f127cc0e891759
        6aca149f27f127cc0e89175a
        6aca14e227f127cc0e89175b
        6aca153827f127cc0e89175c
        6aca156c27f127cc0e89175d
        6aca15b727f127cc0e89175e
        6aca160c27f127cc0e89175f
        6aca163227f127cc0e891760
        6aca168427f127cc0e891761
        6aca16c027f127cc0e891762
        6aca16de27f127cc0e891763
        6aca170327f127cc0e891764
        6aca174227f127cc0e891765
        6aca178227f127cc0e891766
        6aca17de27f127cc0e891767
        6aca180d27f127cc0e891768
        6aca184727f127cc0e891769
        6aca188c27f127cc0e89176a
        6aca18bb27f127cc0e89176b
        6aca18fa27f127cc0e89176c
        6aca192027f127cc0e89176d
        6aca197227f127cc0e89176e
        6aca198f27f127cc0e89176f
        6aca19bd27f127cc0e891770
        6aca19f127f127cc0e891771
        6aca1a1927f127cc0e891772
        6aca1a5f27f127cc0e891773
        6aca1a9d27f127cc0e891774
        6aca1ae127f127cc0e891775
        6aca1b1827f127cc0e891776
        6aca1bcd27f127cc0e891777
        6aca1bfc27f127cc0e891778
        6aca1c2e27f127cc0e891779
        6aca1c7427f127cc0e89177a
        6aca1cd927f127cc0e89177b
        6aca1cf527f127cc0e89177c
        6aca1d1827f127cc0e89177d
        6aca1d4d27f127cc0e89177e
        6aca1d7327f127cc0e89177f
        6aca1dae27f127cc0e891780
        6aca1def27f127cc0e891781
        6aca1e1527f127cc0e891782
        6aca1e5e27f127cc0e891783
        6aca1e8a27f127cc0e891784
        6aca1eb527f127cc0e891785
        6aca1ee827f127cc0e891786
        6aca1f2027f127cc0e891787
        6aca1f6227f127cc0e891788
        6ad49bd327f127cc0e891952
    ]],
    vehicles = [[
        64d70a0411e8c106b47e7bc4
        64e177c672ae2045fa3ce7f5
        64e5d7e7dba250a806f0e0c9
        64e5d94cdba250a806f0e0ca
        64fb063612a1eca080ae0b7b
        65100d579ccf8f2d16cbf240
        65100dc09ccf8f2d16cbf241
        65100ff12a91e4fd3a9b325f
        6510100e2a91e4fd3a9b3260
        651010502a91e4fd3a9b3261
        6510106a2a91e4fd3a9b3262
        65408b56e4e5e6a8f626cc26
        654c6ee55f0e797d68ebba56
        65d367df4d0a14b1f9e0587c
        65d368924d0a14b1f9e0587d
        65d36a9e4d0a14b1f9e0587e
        670b6b810932eb0782f3e0d1
        6713195b0932eb0782f3e0d4
        67df6729abae89b678a25c8c
        681c7311df6b075db726f0c2
        681c7345df6b075db726f0c3
        681f0146e86a204e8bb964ab
        683c38ee08e3d3b12d3803d0
        683ddda408e3d3b12d3803e3
        683dddb208e3d3b12d3803e4
        683dddea08e3d3b12d3803e5
        683dde2608e3d3b12d3803e6
        684309ff08e3d3b12d3803fa
        68430a3408e3d3b12d3803fb
        68430a7708e3d3b12d3803fc
        68430ac008e3d3b12d3803fd
        68430b2408e3d3b12d3803fe
        684d8824f8879759774dcc02
        684d8839f8879759774dcc03
        684d8862f8879759774dcc04
        684d8a76f8879759774dcc07
        684d8b1af8879759774dcc08
        684d8c21f8879759774dcc0a
        684d8e2df8879759774dcc0b
        684d8e5df8879759774dcc0c
        684d9161f8879759774dcc12
        684f5f8bf8879759774dcc29
        684f5f91f8879759774dcc2a
        684f60c6f8879759774dcc2b
        684f63d2f8879759774dcc2c
        684f63daf8879759774dcc2d
        684f6479f8879759774dcc2e
        684f672af8879759774dcc2f
        6851d81bf8879759774dcc3e
        6858c1f0f8879759774dcc4d
        6858c1f6f8879759774dcc4e
        6858c234f8879759774dcc4f
        685f2e27d9913f89a9a6df6f
        687485e9482a5d99a3df6aa3
        68748676482a5d99a3df6aa4
        687486ff482a5d99a3df6aa5
        6874874f482a5d99a3df6aa6
        687487ca482a5d99a3df6aa7
        6874881f482a5d99a3df6aa8
        687488cc482a5d99a3df6aa9
        68748931482a5d99a3df6aaa
        687489e0482a5d99a3df6aab
        689e1a046c38d5e9f6f13705
        689e1aed6c38d5e9f6f13706
        689e1b516c38d5e9f6f13707
        689e1be36c38d5e9f6f13708
        689e1e6f6c38d5e9f6f13709
        689e5eca6c38d5e9f6f1370f
        689e5f1a6c38d5e9f6f13710
        689e5f8d6c38d5e9f6f13711
        689e62cd6c38d5e9f6f13713
        689ee9286c38d5e9f6f13714
        68a0c5e000b7a7359e9342ba
        68a0e36500b7a7359e9342bb
        68a0e56800b7a7359e9342bc
        68a115c800b7a7359e9342c7
        68a1163200b7a7359e9342c8
        68a1169c00b7a7359e9342c9
        68a1177900b7a7359e9342ca
        68a117a400b7a7359e9342cb
        68a1182600b7a7359e9342cc
        68a1185e00b7a7359e9342cd
        68a118a500b7a7359e9342ce
        68a1191900b7a7359e9342cf
        68a183c000b7a7359e9342d0
        68c18851f9a418ea3b4b0192
        68c18921f9a418ea3b4b0193
        68c2e36bf9a418ea3b4b0194
        68d1506f5ddab6f21778bb4a
        68d151905ddab6f21778bb4c
        68d162a25ddab6f21778bb4d
        68d164f25ddab6f21778bb4e
        68d183775ddab6f21778bb53
        68d1ae8d5ddab6f21778bb59
        68d1af395ddab6f21778bb5e
        68d1b7975ddab6f21778bb62
        68d1b8025ddab6f21778bb64
        68d1b8255ddab6f21778bb65
        68d1ba455ddab6f21778bb69
        68d1badf5ddab6f21778bb6a
        68d1fcf6744bf82d9b7eb687
        68d286585ddab6f21778bb6d
        68d286815ddab6f21778bb6e
        68d288405ddab6f21778bb77
        68d2899f5ddab6f21778bb7d
        68d28a7b5ddab6f21778bb7f
        68d41dbe5ddab6f21778bb89
        68d41e705ddab6f21778bb8a
        68d41ea55ddab6f21778bb8b
        68d41ece5ddab6f21778bb8c
        68d41ef95ddab6f21778bb8d
        68d41fbe5ddab6f21778bb8e
        68d420275ddab6f21778bb8f
        68d4205e5ddab6f21778bb90
        68d421115ddab6f21778bb91
        68d421515ddab6f21778bb92
        68d421ab5ddab6f21778bb93
        68d421f25ddab6f21778bb94
        68d422505ddab6f21778bb95
        68d422a25ddab6f21778bb96
        68d422e95ddab6f21778bb97
        68d4237a5ddab6f21778bb98
        68d4243b5ddab6f21778bb99
        68d426aa5ddab6f21778bb9a
        68d426d25ddab6f21778bb9b
        68d427335ddab6f21778bb9c
        68d4275d5ddab6f21778bb9d
        68d427eb5ddab6f21778bb9e
        68d428815ddab6f21778bb9f
        68d429025ddab6f21778bba0
        68d4298b5ddab6f21778bba1
        68d85c045ddab6f21778bba8
        68d85c405ddab6f21778bba9
        68d85c985ddab6f21778bbaa
        68d85cf45ddab6f21778bbab
        68d85d4a5ddab6f21778bbac
        68fd0c0397da5e8391352482
        693c74dedd8870be9ddcd255
        697d13d3fc680d64e0e8633a
        69d2ccf0d677162ac1d6e84e
        69d2cd51d677162ac1d6e84f
        69de21e2d677162ac1d6e9da
        6a3bcd8d41eb96d50630969d
        6a3bcdbe41eb96d50630969e
        6a3ec0f241eb96d506309714
        6a760ec841eb96d50630a015
        6aa44aa727f127cc0e8912e3
        6aa44b1927f127cc0e8912e4
        6aa44bf127f127cc0e8912e5
        6aa44c5b27f127cc0e8912e6
        6aa44ca627f127cc0e8912e7
        6aa44d3b27f127cc0e8912e8
        6aa44d6c27f127cc0e8912e9
        6aa44e3627f127cc0e8912eb
        6aa44efd27f127cc0e8912ec
        6aa44f3d27f127cc0e8912ed
        6aa44f8727f127cc0e8912ee
        6aa44fbb27f127cc0e8912ef
        6aa4502d27f127cc0e8912f0
        6aa4531b27f127cc0e8912f2
        6aa4538927f127cc0e8912f3
        6aa453c627f127cc0e8912f4
        6aa4541527f127cc0e8912f5
        6aa4545327f127cc0e8912f6
        6aa4549027f127cc0e8912f7
        6aa454c327f127cc0e8912f8
        6aa4550427f127cc0e8912f9
        6aa4555227f127cc0e8912fa
        6aa4559627f127cc0e8912fb
        6aa456b127f127cc0e8912fc
        6aa4576127f127cc0e8912fe
        6aa4584227f127cc0e8912ff
        6aa4588327f127cc0e891300
        6aa458bf27f127cc0e891301
        6aa4590c27f127cc0e891302
        6aa4595027f127cc0e891303
        6aa4598b27f127cc0e891304
        6aa459d927f127cc0e891305
        6aa45a0827f127cc0e891306
        6aa45a8b27f127cc0e891307
        6aa45abb27f127cc0e891308
        6aa45afe27f127cc0e891309
        6aa45b3127f127cc0e89130a
        6aa45b6427f127cc0e89130b
        6aa45ba727f127cc0e89130c
        6aa45c6727f127cc0e89130e
        6aa45c8c27f127cc0e89130f
        6aa45cbe27f127cc0e891310
        6aa45cec27f127cc0e891311
        6aa45d1627f127cc0e891312
        6aa45d4e27f127cc0e891313
        6aa45d9727f127cc0e891314
        6aa45dc527f127cc0e891315
        6aa45e0727f127cc0e891316
        6aa45e3a27f127cc0e891317
        6aa45e6227f127cc0e891318
        6aa45e9d27f127cc0e891319
        6aad172027f127cc0e8913e5
        6ac4fcbf27f127cc0e8916c1
    ]],
    }
    for source, text in pairs(archived) do
        local ids = {}
        for id in text:gmatch("%S+") do ids[id] = true end
        Runtime.catalogObservedIDs[source] = ids
    end
end

function Runtime.initialFirstSeen(source, entry, now)
    local ids = Runtime.catalogObservedIDs[source]
    if type(entry) == "table" and entry.id ~= nil and ids
        and ids[tostring(entry.id)] == true and now >= Runtime.catalogObservedAt then
        return Runtime.catalogObservedAt
    end
    return now
end

local function updateFirstSeen()
    if not Runtime.storageReady(true) or not AMVGG.ready then return end
    local now = os.time()
    local changed, visited = false, false
    local baselines = Runtime.historyBaselines(FirstSeen)
    for id, value in pairs(FirstSeen.items) do
        local valid = Runtime.firstSeenTimestamp(value, now)
        if valid == nil or valid ~= value then
            Runtime.repairFirstSeen(id, valid or now)
            changed = true
        end
    end
    for source, database in pairs(AMVGG.categories) do
        -- Only a successfully verified, fresh catalog establishes its baseline.
        if type(database) == "table" and Runtime.categoryPriceReady(source) then
            visited = true
            local established, migrated = Runtime.inferHistoryBaseline(FirstSeen, source, database)
            if migrated then changed = true end
            local baseline = not established
            for key, entry in pairs(database) do
                local id = entryID(source, key, entry)
                if FirstSeen.items[id] == nil then
                    FirstSeen.items[id] = baseline and Runtime.initialFirstSeen(source, entry, now) or now
                    changed = true
                end
            end
            if baseline then baselines[source] = true changed = true end
        end
    end
    if visited and FirstSeen.initialized ~= true then
        FirstSeen.initialized = true
        changed = true
    end
    if changed then
        Runtime.firstSeenDirty = true
        Runtime.historyRevision = (Runtime.historyRevision or 0) + 1
        Runtime.newPolicyEpoch = (Runtime.newPolicyEpoch or 0) + 1
        Runtime.nextNewExpiry = nil
    end
    if Runtime.firstSeenDirty then Runtime.persistFirstSeen() end
end

function Runtime.requestHistoryUpdate()
    local previous=Runtime.historyUpdateJob
    if type(previous)=="thread" and coroutine.status(previous)~="dead" then return end
    local thread=Runtime.task.spawn(function()
        local ok=Runtime.runBounded(updateFirstSeen,8,Runtime.alive)
        if not ok and Runtime.firstSeenDirty then
            Runtime.firstSeenDurable=false
            Runtime.scheduleHistoryRetry()
        end
        if Runtime.historyUpdateJob==coroutine.running() then Runtime.historyUpdateJob=nil end
    end)
    if type(thread)=="thread" and coroutine.status(thread)~="dead" then Runtime.historyUpdateJob=thread end
end


function Runtime.newPolicySignature()
    local now = os.time()
    if Runtime.nextNewExpiry and now >= Runtime.nextNewExpiry then
        Runtime.newPolicyEpoch = (Runtime.newPolicyEpoch or 0) + 1
        Runtime.nextNewExpiry = nil
    end
    return Runtime.newPolicyEpoch or 0
end

local function isNewEntry(source, entry)
    Runtime.newPolicySignature()
    if type(entry) ~= "table" or not source then return false, 0 end
    if (num(Settings.newItemHours) or 24) <= 0 then return false, 0 end
    if Runtime.firstSeenReadFailed or Runtime.fileReadBlocked[FIRST_SEEN_FILE] then return true, 0 end
    local id = entryID(source, normalize(entry.name or ""), entry)
    local now = os.time()
    local stored = FirstSeen.items[id]
    if stored == nil then
        local established, migrated = Runtime.inferHistoryBaseline(FirstSeen, source, AMVGG.categories[source])
        if migrated then
            Runtime.firstSeenDirty = true
            Runtime.historyRevision = (Runtime.historyRevision or 0) + 1
            Runtime.newPolicyEpoch = (Runtime.newPolicyEpoch or 0) + 1
            Runtime.nextNewExpiry = nil
        end
        -- An absent local baseline is not evidence that an item is old.
        -- Preserve the archived observation when available; otherwise quarantine.
        stored = not established and Runtime.initialFirstSeen(source, entry, now) or now
        Runtime.repairFirstSeen(id, stored)
    end
    local seen = Runtime.firstSeenTimestamp(stored, now)
    if seen == nil or seen ~= stored then
        seen = seen or now
        Runtime.repairFirstSeen(id, seen)
    end
    if seen == 0 then return false, 0 end
    local age = now - seen
    local maxAge = (num(Settings.newItemHours) or 24) * 3600
    local active = age >= 0 and age < maxAge
    if active then Runtime.nextNewExpiry = math.min(Runtime.nextNewExpiry or math.huge, seen + maxAge) end
    return active, age
end



--============================================================
-- EFFECTIVE ITEM VALUE
--============================================================

local function effectiveItemValue(item)
    local analysis = analyzeItem(item)

    local entry, source = analysis.entry, analysis.source

    if
        entry
        and source
    then

        local isNew,
            age =
            isNewEntry(
                source,
                entry
            )

        if isNew then

            return {

                known =
                    true,

                newIgnored =
                    true,

                estimated =
                    false,

                value =
                    0,

                name =
                    tostring(
                        entry.name
                        or getItemName(
                            item
                        )
                    ),

                age =
                    age,

                analysis = analysis,
            }
        end
    end


    if
        not analysis
        or type(
            analysis.value
        ) ~= "number"
    then

        return {

            known =
                false,

            newIgnored =
                false,

            estimated =
                false,

            value =
                0,

            name =
                analysis
                and analysis.name
                or getItemName(
                    item
                ),

            analysis = analysis,

            reason =
                analysis
                and analysis.reason
                or "UNKNOWN",
        }
    end

    return {

        known =
            true,

        newIgnored =
            false,

        estimated =
            analysis.estimated
            == true,

        value =
            analysis.value,

        name =
            analysis.name,

        analysis =
            analysis,
    }
end


--============================================================
-- PLAYER HELPERS
--============================================================

function Runtime.playerID(value)
    local id
    if typeof(value) == "Instance" then
        local ok, result = pcall(function() return value.UserId end)
        if ok then id = result end
    elseif type(value) == "table" then
        id = value.UserId or value.userId or value.user_id or value.id
    elseif type(value) == "number" or type(value) == "string" then
        id = value
    end
    id = num(id)
    if id and id > 0 and id % 1 == 0 then return id end
end

local function playerName(value)
    if typeof(value) == "Instance" then return tostring(value.Name) end
    if type(value) == "table" then
        return tostring(value.Name or value.name or value.username or value.player_name or Runtime.playerID(value) or "Unknown")
    end
    return tostring(value or "Unknown")
end

local function isMe(value)
    if value == LocalPlayer then return true end
    local id = Runtime.playerID(value)
    if id then return id == LocalPlayer.UserId end
    if type(value) == "table" and (value.UserId ~= nil or value.userId ~= nil or value.user_id ~= nil or value.id ~= nil) then return false end
    return playerName(value):lower() == LocalPlayer.Name:lower()
end


--============================================================
-- TRADE DATA
--============================================================

function Runtime.offerAccepted(offer)
    return type(offer)=="table" and (offer.negotiated==true or offer.accepted==true or offer.is_accepted==true)
end

function Runtime.tradeInConfirmation(trade)
    if type(trade) ~= "table" then return false end
    local stage = tostring(trade.current_stage or trade.stage or trade.state or ""):lower()
    return trade.confirming == true or trade.confirmation_started == true or stage:find("confirm", 1, true) ~= nil
end

local function getTrade()
    local failed=false
    for _,key in ipairs({"trade","trading"}) do
        local ok,trade=Runtime.atomicCheck(function() return pcall(ClientData.get,key) end)
        if ok and type(trade)=="table" and (trade.sender or trade.recipient or trade.sender_offer or trade.recipient_offer) then
            Runtime.lastTradeReadStatus,Runtime.lastTrustedTrade="FOUND",trade
            return trade,"FOUND"
        end
        if not ok or (trade ~= nil and trade ~= false) then failed=true end
    end
    local status=failed and "ERROR" or "ABSENT"
    Runtime.lastTradeReadStatus=status
    if status=="ABSENT" then Runtime.lastTrustedTrade=nil Runtime.acceptPending=nil end
    if status=="ERROR" and Runtime.onTradeReadError and not Runtime.handlingTradeReadError then
        Runtime.handlingTradeReadError = true
        local handled, why = pcall(Runtime.onTradeReadError)
        Runtime.handlingTradeReadError = nil
        if not handled then warn("[AM TRADE READ CANCELLATION] " .. tostring(why)) end
    end
    return nil,status
end

local function getTradeSides(trade)

    if type(trade) ~= "table" then
        return nil
    end

    if isMe(
        trade.sender
    )
    then

        return

            trade.sender_offer,
            trade.recipient_offer,
            trade.sender,
            trade.recipient
    end

    if isMe(
        trade.recipient
    )
    then

        return

            trade.recipient_offer,
            trade.sender_offer,
            trade.recipient,
            trade.sender
    end

    return nil
end


local function getOfferItems(offer)
    if type(offer) ~= "table" then return {} end
    local raw = type(offer.items) == "table" and offer.items or offer.offer_items
    if type(raw) ~= "table" then return {} end
    local result
    for key, item in pairs(raw) do
        local resolved = Runtime.resolveItem(item)
        if resolved ~= item then
            if not result then result = table.clone(raw) end
            result[key] = resolved
        end
    end
    return result or raw
end

local function itemUID(item)

    if type(item) ~= "table" then
        return nil
    end

    return

        item.unique
        or item.uid
        or item.id
end


local function countOfferItems(offer)

    local count =
        0

    for _ in pairs(
        getOfferItems(
            offer
        )
    ) do

        count =
            count
            + 1
    end

    return count
end


function Runtime.instanceUID(item)
    if type(item) ~= "table" then return nil end
    local uid = item.unique or item.uid
    if type(uid) == "string" and uid ~= "" then return uid end
    if type(uid) == "number" and num(uid) and uid >= 0 then return tostring(uid) end
    return nil
end

local function itemSignature(item)
    if type(item) ~= "table" then return "INVALID ITEM" end
    return string.format("%q:%q:%q:%q", tostring(itemUID(item) or "?"),
        tostring(item.kind), tostring(item.category), tostring(getVariant(item)))
end

function Runtime.itemValuationSignature(item)
    if type(item) ~= "table" then return "INVALID ITEM" end
    local values = {itemSignature(item), string.format("%q", getItemName(item))}
    local properties = type(item.properties) == "table" and item.properties or {}
    local db = getItemDB(item)
    for _, source in ipairs({item, properties, type(db) == "table" and db or {}}) do
        for _, field in ipairs({"rarity", "pet_rarity", "petRarity", "rarity_name", "rarityName"}) do
            local value = source[field]
            if type(value) == "table" then value = value.name or value.Name or value.value or value.Value end
            values[#values + 1] = string.format("%q:%q", type(value), tostring(value))
        end
    end
    return table.concat(values, ":")
end

function Runtime.offerValuationSignature(offer)
    local values = {}
    for _, item in pairs(getOfferItems(offer)) do values[#values + 1] = Runtime.itemValuationSignature(item) end
    table.sort(values)
    return table.concat(values, "|")
end

local function offerSignature(offer)

    local list =
        {}

    for _,
        item in pairs(
            getOfferItems(
                offer
            )
        )
    do

        list[
            #list + 1
        ] =
            itemSignature(
                item
            )
    end

    table.sort(
        list
    )

    return
        table.concat(
            list,
            "|"
        )
end


local function fullSignature(
    mine,
    theirs
)

    return

        offerSignature(
            mine
        )

        .. " >>> "

        .. offerSignature(
            theirs
        )
end


--============================================================
-- EVALUATE OFFER
--============================================================

function Runtime.partnerKey(partner)
    local id = Runtime.playerID(partner)
    if id then return "id:" .. tostring(id) end
    return "name:" .. playerName(partner):lower()
end

function Runtime.tradeID(trade)
    if type(trade) ~= "table" then return nil end
    local id = trade.trade_id or trade.id
    if type(id) == "string" and id ~= "" then return id end
    if type(id) == "number" and num(id) and id >= 0 then return tostring(id) end
    return nil
end

function Runtime.tradeKey(trade, partner)
    local id = Runtime.tradeID(trade)
    if id == nil then return nil end
    return string.format("%q:%q", id, Runtime.partnerKey(partner))
end

-- Only small, synchronous reads belong in the final dispatch check. Catalog
-- searches may yield and must finish before entering this check. If a data
-- provider unexpectedly yields here, discard the check instead of resuming it
-- with an old trade and sending an unsafe command.
function Runtime.atomicCheck(check)
    local thread = coroutine.create(check)
    local result = table.pack(coroutine.resume(thread))
    if coroutine.status(thread) ~= "dead" then
        Runtime.cancelBounded(thread)
        if Runtime.jobs then Runtime.jobs[thread] = nil end
        return nil, "CONTEXT CHECK YIELDED"
    end
    Runtime.observeProtectedResult(result)
    if not result[1] then return nil, "CONTEXT CHECK FAILED" end
    return table.unpack(result, 2, result.n)
end

function Runtime.priceStateSignature()
    local values = {tostring(AMVGG.version), tostring(AMVGG.ready),
        tostring(AMVGG.loading), tostring(AMVGG.dataStale), tostring(AMVGG.categories), tostring(Runtime.categoryPriceReady(""))}
    local keys = {}
    for slug in pairs(AMVGG.categoryState or {}) do keys[#keys + 1] = slug end
    table.sort(keys)
    for _, slug in ipairs(keys) do
        local state = AMVGG.categoryState[slug]
        values[#values + 1] = table.concat({slug, tostring(state.version),
            tostring(state.ready), tostring(state.stale), tostring(Runtime.categoryPriceReady(slug)), tostring((AMVGG.categories or {})[slug])}, ":")
    end
    return table.concat(values, "|")
end

-- No error handler or cancellation RPC is called from this final read.
-- The ordinary getTrade() path handles read errors on the next controller tick.
function Runtime.readDispatchTrade()
    for _, key in ipairs({"trade", "trading"}) do
        local ok, trade = pcall(ClientData.get, key)
        if ok and type(trade) == "table"
            and (trade.sender or trade.recipient or trade.sender_offer or trade.recipient_offer) then return trade end
    end
    return nil
end

-- Run only inside atomicCheck(). This does not search any price catalog.
function Runtime.fastContext(context, checkMine, checkPrices, priceStamp)
    if not context then return nil, "TRADE_CHANGED" end
    if not Runtime.alive() or not Gui.Parent then return nil, "GUI_CLOSED" end
    if AutoTradeGeneration ~= context.generation or Settings.autoTrade ~= context.auto then return nil, "AUTO_DISABLED" end
    local live = Runtime.readDispatchTrade()
    local mine, theirs, _, partner = getTradeSides(live)
    if not mine or not theirs or Runtime.tradeKey(live, partner) ~= context.key then return nil, "TRADE_CHANGED" end
    if offerSignature(theirs) ~= context.theirs then return nil, "THEIR_CHANGED" end
    if checkMine and offerSignature(mine) ~= context.mine then return nil, "OUR_CHANGED" end
    if checkPrices then
        if Runtime.offerValuationSignature(theirs) ~= context.valuationTheirs then return nil, "THEIR_METADATA_CHANGED" end
        if checkMine and Runtime.offerValuationSignature(mine) ~= context.valuationMine then return nil, "OUR_METADATA_CHANGED" end
        if Runtime.policySignature() ~= context.policy then return nil, "POLICY_CHANGED" end
        if Runtime.newPolicySignature() ~= context.newPolicy then return nil, "NEW_POLICY_CHANGED" end
        if Runtime.priceStateSignature() ~= priceStamp then return nil, "PRICES_CHANGED" end
    end
    -- Also catch a provider synchronously changing automation during its read.
    if not Runtime.alive() or not Gui.Parent then return nil, "GUI_CLOSED" end
    if AutoTradeGeneration ~= context.generation or Settings.autoTrade ~= context.auto then return nil, "AUTO_DISABLED" end
    return live, nil, mine, theirs, priceStamp
end

function Runtime.dispatchStorageReady()
    -- storageReady() may recover or write files. Its preparation already ran;
    -- the final gate only checks flags and never starts a filesystem operation.
    return not Runtime.settingsReadFailed and not Runtime.fileReadBlocked[SETTINGS_FILE]
        and ((num(Settings.newItemHours) or 24)<=0 or (not Runtime.firstSeenReadFailed
            and not Runtime.fileReadBlocked[FIRST_SEEN_FILE] and Runtime.firstSeenDurable~=false))
end

function Runtime.mutationAllowed(live, mine)
    if not mine or Runtime.tradeInConfirmation(live)
        or mine.accepted == true or mine.negotiated == true or mine.is_accepted == true then return false end
    return not Runtime.acceptanceInFlight or not Runtime.acceptanceInFlight(live)
end

function Runtime.captureTrade(trade)
    local generation, auto = AutoTradeGeneration, Settings.autoTrade
    local priceStamp = Runtime.priceStateSignature()
    local live = getTrade()
    local mine, theirs, _, partner = getTradeSides(live)
    local suppliedMine, suppliedTheirs, _, suppliedPartner = getTradeSides(trade)
    if not mine or not theirs or not suppliedMine or not suppliedTheirs
        or not Runtime.tradeID(live) or not Runtime.tradeID(trade)
        or Runtime.tradeKey(live, partner) ~= Runtime.tradeKey(trade, suppliedPartner)
        or fullSignature(mine, theirs) ~= fullSignature(suppliedMine, suppliedTheirs) then return nil end
    local context = {
        key = Runtime.tradeKey(live, partner), generation = generation, auto = auto,
        prices = AMVGG.version, priceSignature = Runtime.offerPriceSignature(mine,theirs), policy = Runtime.policySignature(), newPolicy = Runtime.newPolicySignature(),
        mine = offerSignature(mine), theirs = offerSignature(theirs),
        valuationMine = Runtime.offerValuationSignature(mine), valuationTheirs = Runtime.offerValuationSignature(theirs),
    }
    if not Runtime.atomicCheck(function() return Runtime.fastContext(context, true, true, priceStamp) end) then return nil end
    return context
end

function Runtime.liveContext(context, checkMine, checkPrices)
    if not context then return nil, "TRADE_CHANGED" end
    if not Runtime.alive() or not Gui.Parent then return nil, "GUI_CLOSED" end
    if AutoTradeGeneration ~= context.generation or Settings.autoTrade ~= context.auto then return nil, "AUTO_DISABLED" end
    local priceStamp = checkPrices and Runtime.priceStateSignature() or nil
    local live = getTrade()
    local mine, theirs, _, partner = getTradeSides(live)
    if not mine or not theirs or Runtime.tradeKey(live, partner) ~= context.key then return nil, "TRADE_CHANGED" end
    if offerSignature(theirs) ~= context.theirs then return nil, "THEIR_CHANGED" end
    if checkMine and offerSignature(mine) ~= context.mine then return nil, "OUR_CHANGED" end
    if checkPrices then
        if context.valuationTheirs ~= Runtime.offerValuationSignature(theirs) then return nil, "THEIR_METADATA_CHANGED" end
        if checkMine and context.valuationMine ~= Runtime.offerValuationSignature(mine) then return nil, "OUR_METADATA_CHANGED" end
        if not Runtime.offerPricesReady(mine,theirs) then return nil,"PRICES_UNAVAILABLE" end
        if context.priceSignature ~= Runtime.offerPriceSignature(mine,theirs) then return nil,"PRICES_CHANGED" end
        if Runtime.newPolicySignature() ~= context.newPolicy then return nil, "NEW_POLICY_CHANGED" end
        if Runtime.policySignature() ~= context.policy then return nil, "POLICY_CHANGED" end
    end
    return Runtime.atomicCheck(function() return Runtime.fastContext(context, checkMine, checkPrices, priceStamp) end)
end

function Runtime.optimizationKey(theirOffer)
    return Runtime.offerValuationSignature(theirOffer) .. "|AMVGG=" .. tostring(AMVGG.version) .. "|POLICY=" .. Runtime.policySignature()
        .. "|INVENTORY=" .. Runtime.inventorySignature() .. "|NEW=" .. tostring(Runtime.newPolicySignature())
end


local function evaluateOffer(
    offer,
    options
)

    options =
        type(options) == "table"
        and options
        or {}

    local allowEstimated =
        options.allowEstimated
        == true

    local minValue =
        math.max(
            0,
            tonumber(options.minValue)
            or 0
        )

    local ignoreBelowMin =
        options.ignoreBelowMin
        == true

    local demandSide = options.demandSide
    local result = {
        effectiveTotal = 0,
        demandUnknown = 0,
        demandUnknownNames = {},

        total =
            0,

        count =
            0,

        unknown =
            0,

        estimated =
            0,

        newIgnored =
            0,

        belowMin =
            0,

        hardBlocked =
            0,

        hardBlockedNames =
            {},

        unwantedIncomingIgnored =
            0,

        unwantedIncomingNames =
            {},

        unknownNames =
            {},

        estimatedNames =
            {},

        newNames =
            {},

        belowMinNames =
            {},

        items =
            {},
    }
    local seenUIDs = {}

    for _,
        item in pairs(
            getOfferItems(
                offer
            )
        )
    do

        result.count =
            result.count
            + 1

        local uid = Runtime.instanceUID(item)
        if uid and seenUIDs[uid] then result.integrityError = true continue end
        if uid then seenUIDs[uid] = true end

        local data =
            effectiveItemValue(
                item
            )

        local row = {
            rawValue = data.value,
            isRealPet = data.analysis and data.analysis.isRealPet == true or false,
            variant = getVariant(item),
            rawDemand = data.analysis and data.analysis.rawDemand or nil,
            demandStars = data.analysis and data.analysis.demandStars or nil,
            effectiveValue = 0,
            effectiveRule = "IGNORED",

            raw =
                item,

            data =
                data,

            ignoredByMin =
                false,

            ignoredIncomingUnwanted =
                false,

            ignoredIncomingReason =
                nil,

            bypassedOwnMinimum =
                false,
        }

        result.items[
            #result.items + 1
        ] = row

        if isHardBlockedItem(item) then
            result.hardBlocked =
                result.hardBlocked + 1

            result.hardBlockedNames[
                #result.hardBlockedNames + 1
            ] = data.name

            row.hardBlocked = true
            continue
        end

        local incomingReason = Runtime.incomingItemIgnoreReason(item, options)
        if incomingReason then
            result.unwantedIncomingIgnored += 1
            result.unwantedIncomingNames[#result.unwantedIncomingNames + 1] = data.name
            row.ignoredIncomingUnwanted, row.ignoredIncomingReason = true, incomingReason
            continue
        end

        if demandSide == "mine" and row.isRealPet then
            local ownReason = DemandPolicy.ownAnalysisReason(data.analysis)
            if ownReason then
                result.demandUnknown = result.demandUnknown + 1
                result.demandUnknownNames[#result.demandUnknownNames + 1] = data.name
            end
        end

        local function addKnownValue()

            local bypassOwnMinimum =
                options.bypassOwnMinimumForUnwanted == true
                and Runtime.bypassOwnMinimum(item, data.name)

            if
                type(data.value) == "number"
                and data.value < minValue
                and not bypassOwnMinimum
            then

                result.belowMin =
                    result.belowMin
                    + 1

                result.belowMinNames[
                    #result.belowMinNames + 1
                ] =
                    data.name

                row.ignoredByMin =
                    ignoreBelowMin

                if ignoreBelowMin then
                    return
                end
            elseif
                type(data.value) == "number"
                and data.value < minValue
                and bypassOwnMinimum
            then
                row.bypassedOwnMinimum = true
            end

            if num(data.value) == nil or data.value < 0 or num(result.total + data.value) == nil then
                result.numericError = true
                return
            end
            result.total += data.value

            if demandSide == "theirs" then
                local credit, rule, minimumWinPercent = DemandPolicy.credit(
                    data.value, data.analysis, Settings.itemMinimumWinPercent, options.ownThreeStar == true
                )
                row.effectiveRule, row.minimumWinPercent = rule, minimumWinPercent
                if credit == nil then
                    result.demandUnknown = result.demandUnknown + 1
                    result.demandUnknownNames[#result.demandUnknownNames + 1] = data.name
                    return
                end
                row.effectiveValue = credit
            else
                row.effectiveValue = data.value
                row.effectiveRule = "RAW"
            end
            if num(row.effectiveValue) == nil or row.effectiveValue < 0
                or num(result.effectiveTotal + row.effectiveValue) == nil then
                result.numericError = true
                return
            end
            result.effectiveTotal += row.effectiveValue
        end

        if data.known then

            if data.newIgnored then

                result.newIgnored =
                    result.newIgnored
                    + 1

                result.newNames[
                    #result.newNames + 1
                ] =
                    data.name

            elseif
                data.estimated
            then

                result.estimated =
                    result.estimated
                    + 1

                result.estimatedNames[
                    #result.estimatedNames + 1
                ] =
                    data.name

                if
                    allowEstimated
                    or not Settings.blockEstimated
                then
                    addKnownValue()
                end

            else
                addKnownValue()
            end

        else

            result.unknown =
                result.unknown
                + 1

            result.unknownNames[
                #result.unknownNames + 1
            ] =
                data.name
        end
    end

    return result
end

local function profitPercent(
    mine,
    theirs
)

    if
        type(mine)
            ~= "number"
        or type(theirs)
            ~= "number"
        or mine <= 0
    then

        return nil
    end

    mine, theirs = num(mine), num(theirs)
    if not mine or not theirs or num(theirs - mine) == nil then return nil end
    return num(((theirs - mine) / mine) * 100)
end


--============================================================
-- REMOTE RESOLUTION
--============================================================

local function scanRemote(name)

    local API =
        RS:
        FindFirstChild(
            "API"
        )

    if API then

        local direct =
            API:
            FindFirstChild(
                name
            )

        if direct and Runtime.remoteEndpointUsable(direct) then
            return direct
        end

        for _,
            object in ipairs(
                API:GetDescendants()
            )
        do

            if
                object.Name == name
                and Runtime.remoteEndpointUsable(object)
                and (
                    object:IsA(
                        "RemoteEvent"
                    )
                    or object:IsA(
                        "RemoteFunction"
                    )
                )
            then

                return object
            end
        end
    end

    return nil
end


local function routerGet(name,current,allowStopped)
    if type(RouterClient)~="table" then return nil end
    current=current or Runtime.alive
    for _,method in ipairs({"static","self"}) do
        if not current() then return nil end
        local ok,result=Runtime.runBounded(function()
            local getter=RouterClient.get
            if type(getter)~="function" then return nil end
            if method=="static" then return getter(name) end
            return getter(RouterClient,name)
        end,.15,current,allowStopped)
        if ok and current() and Runtime.remoteEndpointUsable(result) then return result end
    end
end

local function resolveRemote(list,current,allowStopped)
    if type(list)=="string" then list={list} end
    current=current or Runtime.alive
    -- Check every already replicated endpoint before waiting on the router.
    for _,name in ipairs(list) do
        if not current() then return nil end
        local remote=scanRemote(name)
        if remote and Runtime.remoteEndpointUsable(remote) then return remote,name end
    end
    for _,name in ipairs(list) do
        if not current() then return nil end
        local remote=routerGet(name,current,allowStopped)
        if remote and Runtime.remoteEndpointUsable(remote) then return remote,name end
    end
end


local TradeRemote = {}
Runtime.tradeRemoteNames = {
    SendRequest = {"TradeAPI/SendTradeRequest", "TradeAPI/BeginTrade", "TradeAPI/RequestTrade"},
    Add = {"TradeAPI/AddItemToOffer", "TradeAPI/AddItem"},
    Remove = {"TradeAPI/RemoveItemFromOffer", "TradeAPI/RemoveItem"},
    Accept = {"TradeAPI/AcceptNegotiation", "TradeAPI/AcceptTrade"},
    Unaccept = {"TradeAPI/UnacceptNegotiation", "TradeAPI/UnacceptTrade"},
    Confirm = {"TradeAPI/ConfirmTrade"},
    Decline = {"TradeAPI/DeclineTrade", "TradeAPI/CancelTrade"},
    QuickChat = {"TradeAPI/SendQuickChat"},
}
Runtime.tradeRemoteRetryAt = {}
function Runtime.remoteEndpointUsable(remote)
    if typeof(remote) == "Instance" then
        local ok, usable = pcall(function()
            return remote.Parent ~= nil and (remote:IsA("RemoteEvent") or remote:IsA("RemoteFunction"))
        end)
        return ok and usable == true
    end
    if type(remote) == "function" then return true end
    if type(remote) ~= "table" or rawget(remote, "Destroyed") == true or rawget(remote, "Alive") == false then return false end
    local fireOK, fire = pcall(function() return remote.FireServer end)
    local invokeOK, invoke = pcall(function() return remote.InvokeServer end)
    return (fireOK and type(fire) == "function") or (invokeOK and type(invoke) == "function")
end
function Runtime.invalidateTradeRemote(remote)
    for operation in pairs(Runtime.tradeRemoteNames) do
        if rawget(TradeRemote, operation) == remote then
            rawset(TradeRemote, operation, nil)
            rawset(TradeRemote, operation .. "Name", nil)
            Runtime.tradeRemoteRetryAt[operation] = nil
        end
    end
end
function Runtime.staleRemoteFailure(remote, message)
    if not Runtime.remoteEndpointUsable(remote) then return true end
    message = tostring(message):lower()
    for _, marker in ipairs({"destroyed", "not a valid member", "no longer exists", "unsupported remote", "endpoint disconnected"}) do
        if message:find(marker, 1, true) then return true end
    end
    return false
end
function Runtime.resolveTradeRemote(operation,cancellationCurrent)
    local names = Runtime.tradeRemoteNames[operation]
    if not names then return nil end
    local detached=type(cancellationCurrent)=="function"
    local function current()
        if detached then return cancellationCurrent()==true end
        return Runtime.alive() and not Runtime.permissionFailure
    end
    if not current() then return nil end
    local existing = rawget(TradeRemote, operation)
    if existing and Runtime.remoteEndpointUsable(existing) then return existing end
    if existing then Runtime.invalidateTradeRemote(existing) end
    local now = os.clock()
    if now < (Runtime.tradeRemoteRetryAt[operation] or 0) then return nil end
    Runtime.tradeRemoteRetryAt[operation] = now + 1
    local ok,remote,name=Runtime.runBounded(function() return resolveRemote(names,current,detached) end,1.25,current,detached)
    if not ok or not current() then return nil end
    if remote and Runtime.remoteEndpointUsable(remote) then
        rawset(TradeRemote, operation, remote)
        rawset(TradeRemote, operation .. "Name", name)
        Runtime.tradeRemoteRetryAt[operation] = nil
    end
    return remote and Runtime.remoteEndpointUsable(remote) and remote or nil
end
function Runtime.scheduleTradeRemote(operation)
    if not Runtime.alive() or not Runtime.tradeRemoteNames[operation] then return end
    Runtime.remoteResolutionJobs=Runtime.remoteResolutionJobs or {}
    local pending=Runtime.remoteResolutionJobs[operation]
    if type(pending)=="thread" and coroutine.status(pending)~="dead" then return end
    if os.clock()<(Runtime.tradeRemoteRetryAt[operation] or 0) then return end
    -- task.defer schedules the yielding resolution outside __index.
    local thread=Runtime.task.defer(function()
        Runtime.resolveTradeRemote(operation)
        if Runtime.remoteResolutionJobs[operation]==coroutine.running() then
            Runtime.remoteResolutionJobs[operation]=nil
        end
    end)
    if type(thread)=="thread" and coroutine.status(thread)~="dead" then
        Runtime.remoteResolutionJobs[operation]=thread
    end
end
setmetatable(TradeRemote, {__index=function(_,key)
    if Runtime.tradeRemoteNames[key] then Runtime.scheduleTradeRemote(key) end
    return nil
end})
for operation in pairs(Runtime.tradeRemoteNames) do Runtime.resolveTradeRemote(operation) end


local function remoteCall(remote, ...)
    return Runtime.invokeRemote(remote, nil, ...)
end

function Runtime.invokeRemote(remote, expected, ...)
    local generation = AutoTradeGeneration
    if not remote then return false, "REMOTE MISSING" end
    if Runtime.remoteEndpointUsable and not Runtime.remoteEndpointUsable(remote) then
        Runtime.invalidateTradeRemote(remote)
        return false, "REMOTE ENDPOINT UNAVAILABLE"
    end
    local protective = remote==rawget(TradeRemote,"Unaccept") or remote==rawget(TradeRemote,"Decline")
    if protective and (type(expected)~="table" or type(expected.context)~="table") then return false,"CANCEL CONTEXT REQUIRED" end
    if not Runtime.remotePermissionAllowed(remote,protective) then return false,"CLIENT PERMISSION" end
    local chatting = (expected and expected.chat==true) or remote == rawget(TradeRemote,"QuickChat")
    local accepting = remote == rawget(TradeRemote, "Accept")
    local mutation = remote == rawget(TradeRemote, "Add") or remote == rawget(TradeRemote, "Remove")
    -- A legacy caller must not leave Add/Remove unbound to a trade.
    if mutation and not expected then
        if Settings.autoTrade ~= true then return false, "REMOTE CANCELLED" end
        expected = {context=Runtime.captureTrade(getTrade()), confirmation=false, prices=false}
        if not expected.context then return false, "REMOTE CANCELLED" end
    end
    local function expectedCurrent(observeAcceptAdvance)
        if not Runtime.alive() or generation ~= AutoTradeGeneration or not Runtime.remotePermissionAllowed(remote,protective) then return false end
        if chatting and Settings.chatRequests~=true then return false end
        if not expected then return true end
        if expected.idle then return expected.idle() == true end
        if not expected.context or not Settings.autoTrade or expected.context.auto ~= true then return false end
        if expected.prices ~= false and not Runtime.storageReady() then return false end
        local live, _, mine, theirs, priceStamp = Runtime.liveContext(expected.context, expected.mine ~= false, expected.prices ~= false)
        if not live then return false end
        if mutation and not Runtime.mutationAllowed(live, mine) then return false end
        if mutation and expected.rebuildAccepted~=nil and Runtime.offerAccepted(theirs)~=expected.rebuildAccepted then return false end
        if expected.confirmation ~= nil and Runtime.tradeInConfirmation(live) ~= expected.confirmation then
            -- Only observation after this Accept was dispatched may advance
            -- from negotiation to confirmation. The send gate below still
            -- requires negotiation; changed trades/offers/prices/proof fail.
            local naturalAdvance = observeAcceptAdvance == true
                and accepting and expected.confirmation == false
                and Runtime.tradeInConfirmation(live)
            if not naturalAdvance then return false end
        end
        if expected.proof and not Runtime.ownProofCurrent(expected.proof, mine) then return false end
        return true, priceStamp
    end
    if not expectedCurrent() then return false, "REMOTE CANCELLED" end
    Runtime.remoteCalls = Runtime.remoteCalls or {}
    local previous = Runtime.remoteCalls[remote]
    if previous and (not previous.done or previous.uncertain) and os.clock()<previous.expires then return false,"REMOTE BUSY" end
    local args = table.pack(...)
    local before = expected and expected.context or Runtime.captureTrade(getTrade())
    local operation = {done = false, abandoned = false, expires = os.clock() + 30}
    Runtime.remoteCalls[remote] = operation
    local function invoke()
        -- Resolve the callable before the final gate; a lazy endpoint getter
        -- must never introduce an unchecked wait between validation and send.
        local endpoint, receiver, event
        if typeof(remote) == "Instance" then
            receiver = remote
            if remote:IsA("RemoteEvent") then endpoint, event = remote.FireServer, true
            elseif remote:IsA("RemoteFunction") then endpoint = remote.InvokeServer end
        elseif type(remote) == "function" then endpoint = remote
        elseif type(remote) == "table" then
            receiver = remote
            if type(remote.FireServer) == "function" then endpoint = remote.FireServer
            elseif type(remote.InvokeServer) == "function" then endpoint = remote.InvokeServer end
        end
        local valid, priceStamp = expectedCurrent()
        local allowed = valid and Runtime.atomicCheck(function()
            if operation.abandoned or not Runtime.alive() or generation ~= AutoTradeGeneration then return false end
            if expected then
                if expected.idle then
                    if expected.idle() ~= true then return false end
                else
                    local live, _, mine, theirs = Runtime.fastContext(expected.context, expected.mine ~= false, expected.prices ~= false, priceStamp)
                    if not live or Settings.autoTrade ~= true then return false end
                    if expected.prices ~= false and not Runtime.dispatchStorageReady() then return false end
                    if mutation and not Runtime.mutationAllowed(live, mine) then return false end
                    if mutation and expected.rebuildAccepted~=nil and Runtime.offerAccepted(theirs)~=expected.rebuildAccepted then return false end
                    if expected.confirmation ~= nil and Runtime.tradeInConfirmation(live) ~= expected.confirmation then return false end
                    if expected.proof and not Runtime.ownProofCurrent(expected.proof, mine) then return false end
                    local finalLive, _, _, finalTheirs = Runtime.fastContext(expected.context, expected.mine ~= false, expected.prices ~= false, priceStamp)
                    if not finalLive then return false end
                    if mutation and expected.rebuildAccepted~=nil and Runtime.offerAccepted(finalTheirs)~=expected.rebuildAccepted then return false end
                end
            elseif before and not Runtime.fastContext(before, false, false) then return false end
            return Runtime.alive() and generation == AutoTradeGeneration and Runtime.remotePermissionAllowed(remote,protective)
                and (not chatting or (Settings.autoTrade==true and Settings.chatRequests==true))
        end)
        if not allowed then
            operation.done = true
            operation.result = table.pack(false, "REMOTE CANCELLED")
            if Runtime.remoteCalls[remote] == operation then Runtime.remoteCalls[remote] = nil end
            return
        end
        operation.started = true
        if expected and expected.acceptRecord then expected.acceptRecord.started=true end
        if expected and expected.attemptRecord then expected.attemptRecord.started=true end
        local requestRisk=expected and expected.requestRisk
        if remote==rawget(TradeRemote,"SendRequest") and requestRisk then
            requestRisk.expires=os.clock()+requestRisk.duration
            ENV.__AM_ANALYZER_REQUEST_RISK=requestRisk
        end
        local function send()
            if type(endpoint)~="function" then error("UNSUPPORTED REMOTE") end
            if event then endpoint(receiver,table.unpack(args,1,args.n)) return true end
            if receiver then return endpoint(receiver,table.unpack(args,1,args.n)) end
            return endpoint(table.unpack(args,1,args.n))
        end
        local result
        if typeof(remote)=="Instance" then
            -- Native RemoteFunction may wait for the server after dispatch.
            result=table.pack(pcall(send))
        else
            -- A Lua adapter must send synchronously. Closing it at its first
            -- yield prevents a deferred send into a different trade.
            local completed,packed=Runtime.atomicCheck(function()
                return true,table.pack(pcall(send))
            end)
            if not completed then operation.uncertain=true end
            result=completed and packed or table.pack(false,"REMOTE UNCERTAIN: WRAPPER YIELDED")
        end
        Runtime.observeProtectedResult(result,remote)
        if requestRisk and ENV.__AM_ANALYZER_REQUEST_RISK==requestRisk then
            if result[1]==true and result[2]==false then
                ENV.__AM_ANALYZER_REQUEST_RISK=nil -- A definite rejection may try the next argument.
            elseif result[1]==true and not operation.uncertain then
                requestRisk.sent=true
                requestRisk.expires=os.clock()+requestRisk.wait
            end
        end
        operation.done = true
        if result[1] == false and Runtime.staleRemoteFailure and Runtime.staleRemoteFailure(remote, result[2]) then Runtime.invalidateTradeRemote(remote) end
        if not operation.abandoned then operation.result = result end
        if Runtime.remoteCalls[remote]==operation and not operation.uncertain then Runtime.remoteCalls[remote]=nil end
    end
    local thread
    if type(Runtime.task.spawn) == "function" then thread = Runtime.task.spawn(invoke)
    else thread = coroutine.create(invoke) coroutine.resume(thread) end
    operation.thread = thread
    local function cancel(reason)
        operation.abandoned = true
        operation.result = nil
        if type(thread) == "thread" and coroutine.status(thread) ~= "dead" then
            if type(Runtime.task.cancel) == "function" then pcall(Runtime.task.cancel, thread)
            elseif type(coroutine.close) == "function" then pcall(coroutine.close, thread) end
        end
        if Runtime.jobs and thread then Runtime.jobs[thread] = nil end
        return false, reason
    end
    local function current()
        if not Runtime.alive() or generation ~= AutoTradeGeneration then return false end
        -- Add/Remove are expected to change our offer. The send gate validates
        -- its original contents, while observation validates the same trade
        -- and partner offer without rejecting the intended local mutation.
        if not mutation and not expectedCurrent(operation.started == true) then return false end
        return Runtime.atomicCheck(function()
            if not Runtime.alive() or generation ~= AutoTradeGeneration then return false end
            if mutation and (not Runtime.fastContext(expected.context, false, false)
                or Settings.autoTrade ~= true) then return false end
            if before then
                local live = Runtime.readDispatchTrade()
                local mine, theirs, _, partner = getTradeSides(live)
                if not mine or not theirs or Runtime.tradeKey(live, partner) ~= before.key then return false end
            end
            return true
        end) == true
    end
    local deadline = os.clock() + 8
    for _ = 1, 162 do
        if not current() then return cancel("REMOTE CANCELLED") end
        if operation.done then return table.unpack(operation.result, 1, operation.result.n) end
        if os.clock() >= deadline then return cancel("REMOTE TIMEOUT") end
        Runtime.task.wait(0.05)
    end
    return cancel("REMOTE TIMEOUT")
end




--============================================================
-- INVENTORY
--============================================================

local function getInventory()
    -- ClientData is a local snapshot provider. Unexpected waits are failures,
    -- never an empty inventory, and the suspended getter is closed immediately.
    local ok,inventory=Runtime.atomicCheck(function() return pcall(ClientData.get,"inventory") end)
    if ok and type(inventory)=="table" then
        Runtime.lastInventoryReadStatus="FOUND"
        return inventory
    end
    if type(ClientData.get_data)=="function" then
        local called,data=Runtime.atomicCheck(function() return pcall(ClientData.get_data) end)
        if called and type(data)=="table" and type(data.inventory)=="table" then
            Runtime.lastInventoryReadStatus="FOUND"
            return data.inventory
        end
    end
    Runtime.lastInventoryReadStatus="ERROR"
    return nil
end


local function itemLocked(item)

    if
        item.locked == true
        or item.is_locked == true
    then

        return true
    end

    if
        type(
            item.properties
        ) == "table"
        and (
            item.properties.locked
                == true
            or item.properties.is_locked
                == true
        )
    then

        return true
    end

    return false
end


function Runtime.yieldInventoryWork(index, context, prices, generation)
    if index % 256 ~= 0 then return true end
    Runtime.task.wait()
    return Runtime.alive() and prices == AMVGG.version and generation == AutoTradeGeneration
        and (not context or Runtime.liveContext(context, true, true) ~= nil)
end

local function inventoryItems()
    local currentTrade = getTrade()
    local operation = currentTrade and Runtime.captureTrade(currentTrade)
    local prices, generation, scanned = AMVGG.version, AutoTradeGeneration, 0

    local inventory =
        getInventory()

    local result =
        {}

    local seen =
        {}

    if type(inventory) ~= "table" then
        return result
    end

    for category,
        bucket in pairs(
            inventory
        )
    do

        if type(bucket) == "table" then

            for uid,
                raw in pairs(
                    bucket
                )
            do
                scanned += 1
                if not Runtime.yieldInventoryWork(scanned, operation, prices, generation) then return {} end

                if type(raw) == "table" then

                    local item =
                        shallowCopy(
                            raw
                        )

                    item.category =
                        item.category
                        or category

                    item.unique =
                        item.unique
                        or item.uid
                        or uid

                    if
                        item.kind
                        and item.category
                        and item.unique
                        and not itemLocked(
                            item
                        )
                    then

                        local key =
                            tostring(
                                item.unique
                            )

                        if not seen[key] then

                            seen[key] =
                                true

                            result[
                                #result + 1
                            ] =
                                item
                        end
                    end
                end
            end
        end
    end

    return result
end


--============================================================
-- ALLOWED ITEMS
--============================================================

function Runtime.ownOfferProof(context, mine)
    local wanted, proof = {}, {entries={}}
    for _, item in pairs(getOfferItems(mine)) do
        local uid = Runtime.instanceUID(item)
        if not uid or wanted[uid] or itemLocked(item) then return nil end
        wanted[uid] = itemSignature(item)
    end
    local inventory, scanned = getInventory(), 0
    if type(inventory) ~= "table" then return nil end
    for category, bucket in pairs(inventory) do
        if type(bucket) == "table" then
            for key, raw in pairs(bucket) do
                scanned += 1
                if type(raw) == "table" then
                    local item = shallowCopy(raw)
                    item.category, item.unique = item.category or category, item.unique or item.uid or key
                    local uid = Runtime.instanceUID(item)
                    if uid and wanted[uid] then
                        if proof.entries[uid] or itemLocked(item) or itemSignature(item) ~= wanted[uid] then return nil end
                        proof.entries[uid] = {category=category, key=key, signature=wanted[uid]}
                    end
                end
                if scanned % 64 == 0 then
                    Runtime.task.wait()
                    if not Runtime.liveContext(context, true, true) then return nil end
                end
            end
        end
    end
    for uid in pairs(wanted) do if not proof.entries[uid] then return nil end end
    if not Runtime.liveContext(context, true, true) or not Runtime.ownProofCurrent(proof, mine) then return nil end
    return proof
end

function Runtime.ownProofCurrent(proof, mine)
    local inventory = getInventory()
    if type(inventory) ~= "table" then return false end
    local count = 0
    for _, offered in pairs(getOfferItems(mine)) do
        local uid = Runtime.instanceUID(offered)
        local entry = uid and proof.entries[uid]
        local bucket = entry and inventory[entry.category]
        local raw = type(bucket) == "table" and bucket[entry.key]
        if type(raw) ~= "table" or itemLocked(offered) then return false end
        local item = shallowCopy(raw)
        item.category, item.unique = item.category or entry.category, item.unique or item.uid or entry.key
        if itemLocked(item) or itemSignature(item) ~= entry.signature or itemSignature(offered) ~= entry.signature then return false end
        count += 1
    end
    local total = 0 for _ in pairs(proof.entries) do total += 1 end
    return count == total
end

function Runtime.inventorySignature(force)
    local inventory = getInventory()
    if type(inventory) ~= "table" then
        Runtime.inventorySignatureAt, Runtime.inventorySignatureValue = nil, nil
        return "INVENTORY_UNAVAILABLE"
    end
    local now, generation, prices = os.clock(), AutoTradeGeneration, AMVGG.version
    if not force and Runtime.inventorySignatureValue and Runtime.inventorySignatureAt
        and Runtime.inventorySignatureTable == inventory
        and Runtime.inventorySignatureGeneration == generation and Runtime.inventorySignaturePrices == prices
        and now >= Runtime.inventorySignatureAt and now - Runtime.inventorySignatureAt < 2 then
        return Runtime.inventorySignatureValue
    end
    local signatures = {}
    for _, item in ipairs(inventoryItems()) do
        signatures[#signatures + 1] = Runtime.itemValuationSignature(item)
    end
    if generation ~= AutoTradeGeneration or prices ~= AMVGG.version or not Runtime.alive() then
        Runtime.inventorySignatureAt = nil
        return "INVENTORY_SCAN_CANCELLED"
    end
    table.sort(signatures)
    Runtime.inventorySignatureTable, Runtime.inventorySignatureGeneration, Runtime.inventorySignaturePrices = inventory, generation, prices
    Runtime.inventorySignatureAt, Runtime.inventorySignatureValue = os.clock(), table.concat(signatures, "|")
    return Runtime.inventorySignatureValue
end

local function parseAllowed()

    local text =
        tostring(
            Settings.allowedItems
            or ""
        )

    text =
        text:gsub(
            "\n",
            ","
        )

    text =
        text:gsub(
            ";",
            ","
        )

    local result =
        {}

    for part in text:gmatch(
        "[^,]+"
    ) do

        local key =
            normalize(
                part
            )

        if key ~= "" then
            result[key] = true
        end
    end

    return result
end


function Runtime.bypassOwnMinimum(item)
    return CommonPetFilter.shouldBypassOurMinimum(item)
end


local function isAllowed(name, item)
    if Runtime.isExcludedTradeItem(item)
        or (item==nil and (normalize(name)=="whitechefhat" or normalize(name)=="cookie" or normalize(name)=="cokkie")) then return false end

    if HARD_BLOCKED_ITEMS[normalize(name)] then
        return false
    end

    local allowed =
        parseAllowed()

    if next(allowed) == nil then
        return tostring(Settings.allowedItems or ""):match("^%s*$") ~= nil
    end

    if allowed[normalize(name)] == true then return true end
    local canonical = Runtime.catalogNameAlias(item)
    return canonical ~= nil and allowed[normalize(canonical)] == true
end


local function valuedInventory()
    local operation = getTrade() and Runtime.captureTrade(getTrade())
    local prices, generation, scanned = AMVGG.version, AutoTradeGeneration, 0

    local result =
        {}

    for _,
        item in ipairs(
            inventoryItems()
        )
    do
        scanned += 1
        if not Runtime.yieldInventoryWork(scanned, operation, prices, generation) then return {} end

        local data =
            effectiveItemValue(
                item
            )

        local isPet =
            tostring(
                item.category
                or ""
            )
            == "pets"

        local estimatedAllowed =
            data.estimated
            and isPet
            and Settings.allowEstimatedOwnPets
                == true

        if
            data.known
            and not data.newIgnored
            and (
                not data.estimated
                or estimatedAllowed
                or not Settings.blockEstimated
            )
            and data.value > 0
            and (
                data.value
                    >= activeMinItemValue("mine")
                or Runtime.bypassOwnMinimum(item, data.name)
            )
            -- AUTO TRADE must never build an offer from guessed pet values.
            -- Estimated values may still be displayed outside AUTO TRADE,
            -- but the optimizer only receives exact AMVGG variants.
            and not (
                Settings.autoTrade
                and data.estimated
            )
            and DemandPolicy.ownAnalysisReason(data.analysis) == nil

            and isAllowed(data.name, item)
        then

            result[
                #result + 1
            ] = {

                item =
                    item,

                uid =
                    tostring(
                        itemUID(
                            item
                        )
                    ),

                name =
                    data.name,

                variant =
                    getVariant(
                        item
                    ),

                category =
                    tostring(
                        item.category
                        or "unknown"
                    ),

                isPet =
                    isPet,

                isHighDemandPet = data.analysis ~= nil
                    and data.analysis.isRealPet == true and data.analysis.demandStars == 3,

                estimated =
                    data.estimated
                    == true,

                value =
                    data.value,
            }
        end
    end

    table.sort(
        result,
        function(a, b)

            if
                math.abs(
                    a.value - b.value
                )
                < 0.000000001
                and a.isPet ~= b.isPet
            then
                return a.isPet
            end

            return
                a.value
                > b.value
        end
    )

    return result
end

--============================================================
-- OPTIMIZER
--============================================================

local function optimizeOurOffer(
    theirEffectiveTotal, suppliedCandidates, suppliedSlots, incomingEvaluation
)
    -- Compare both policies during the same beam search. A prospective
    -- 3-star outgoing pet must never use the ordinary, less strict cap.
    local cap = tonumber(theirEffectiveTotal) or 0
    local highStarCap
    if incomingEvaluation then
        cap = DemandPolicy.offerCredit(incomingEvaluation, false, Settings.itemMinimumWinPercent)
        highStarCap = DemandPolicy.offerCredit(incomingEvaluation, true, Settings.itemMinimumWinPercent)
        if cap == nil or highStarCap == nil then return {}, 0, 0, "DEMAND UNKNOWN" end
    end
    local searchCap = highStarCap and math.max(cap, highStarCap) or cap
    local operationContext = Runtime.captureTrade(getTrade())
    local initialPrices, initialPolicy, initialGeneration = AMVGG.version, Runtime.policySignature(), AutoTradeGeneration

    if searchCap <= 0 then

        return
            {},
            0,
            cap
    end

    local all = suppliedCandidates or valuedInventory()

    local candidates =
        {}

    for _,
        candidate in ipairs(
            all
        )
    do

        if
            candidate.value
            <= searchCap
        then

            candidates[
                #candidates + 1
            ] =
                candidate
        end
    end

    if #candidates == 0 then

        return
            {},
            0,
            cap
    end

    if #candidates > 140 then
        -- Keep useful multiplicity of equal prices and preserve cheap fillers.
        -- This remains bounded beam search, not a promise of a global optimum.
        local perPrice, diverse = {}, {}
        local multiplicity = math.clamp(math.floor(tonumber(Settings.maxOurItems) or 18), 1, 18)
        for _, candidate in ipairs(candidates) do
            local key = string.format("%.17g:%s:%s", candidate.value, tostring(candidate.isPet), tostring(candidate.isHighDemandPet == true))
            local count = perPrice[key] or 0
            if count < multiplicity then diverse[#diverse + 1] = candidate perPrice[key] = count + 1 end
        end
        if #diverse > 280 then
            -- Keep separate quotas for all outgoing policy classes. A rare
            -- ordinary pet must survive among expensive 3-star pets, and a
            -- rare 3-star pet must survive among ordinary pets and items.
            local groups, indices, selected = {high = {}, pet = {}, item = {}}, {}, {}
            for index, candidate in ipairs(diverse) do
                local key = candidate.isHighDemandPet == true and "high" or (candidate.isPet and "pet" or "item")
                local group = groups[key]
                group[#group + 1] = index
            end
            for _, group in pairs(groups) do
                local count = #group
                if count <= 140 then
                    for _, index in ipairs(group) do indices[index] = true end
                else
                    for index = 1, 35 do indices[group[index]], indices[group[count - index + 1]] = true, true end
                    for index = 0, 69 do indices[group[1 + math.floor(index * (count - 1) / 69)]] = true end
                end
            end
            for index, candidate in ipairs(diverse) do if indices[index] then selected[#selected + 1] = candidate end end
            diverse = selected
        end
        candidates = diverse
    end

    -- Oversized ordinary partials are useful only if an actual remaining
    -- 3-star pet can still complete them under the high-star policy.
    local futureHighMinimum, nextHighMinimum = {}, nil
    if incomingEvaluation then
        for index = #candidates, 1, -1 do
            futureHighMinimum[index] = nextHighMinimum
            local candidate = candidates[index]
            if candidate.isHighDemandPet == true then
                nextHighMinimum = math.min(nextHighMinimum or math.huge, candidate.value)
            end
        end
    end

    local beam = {

        {
            total =
                0,

            petCount =
                0,

            highStar = false,

            list =
                {},
        }
    }

    local width =
        math.max(
            80,
            math.floor(
                tonumber(
                    Settings.optimizerBeam
                )
                or 350
            )
        )

    local maxItems = math.clamp(math.floor(tonumber(suppliedSlots or Settings.maxOurItems) or 18), 1, 18)

    for candidateIndex,
        candidate in ipairs(
            candidates
        )
    do

        if candidateIndex % 16 == 0 then
            Runtime.task.wait()
            if AMVGG.dataStale or AMVGG.version ~= initialPrices
                or Runtime.policySignature() ~= initialPolicy or AutoTradeGeneration ~= initialGeneration
                or (operationContext and not Runtime.liveContext(operationContext, true, true)) then
                return {}, 0, cap, "OPTIMIZATION CONTEXT CHANGED"
            end
        end
        local expanded =
            {}

        for _,
            state in ipairs(
                beam
            )
        do

            expanded[
                #expanded + 1
            ] =
                state

            if
                #state.list
                < maxItems
            then

                local total =
                    state.total
                    + candidate.value

                local highStar = incomingEvaluation ~= nil
                    and (state.highStar == true or candidate.isHighDemandPet == true)
                local stateCap = highStar and highStarCap or searchCap
                if
                    total
                    <= stateCap
                    + 0.000000001
                then

                    local list =
                        {}

                    for index,
                        old in ipairs(
                            state.list
                        )
                    do

                        list[index] =
                            old
                    end

                    list[
                        #list + 1
                    ] =
                        candidate

                    expanded[
                        #expanded + 1
                    ] = {

                        total =
                            total,

                        highStar = highStar,

                        petCount =
                            (
                                state.petCount
                                or 0
                            )
                            + (
                                candidate.isPet
                                and 1
                                or 0
                            ),

                        list =
                            list,
                    }
                end
            end
        end

        for order, state in ipairs(expanded) do
            state.sortOrder = order
            state.sortValue = state.total <= 1000000 and math.floor(state.total * 1e9 + .5) / 1e9 or state.total
        end
        table.sort(expanded, function(a, b)
            if a.sortValue ~= b.sortValue then return a.sortValue > b.sortValue end
            if (a.petCount or 0) ~= (b.petCount or 0) then return (a.petCount or 0) > (b.petCount or 0) end
            return a.sortOrder < b.sortOrder
        end)

        local unique, nextBeam = {}, {}
        local counts = {ordinary = 0, high = 0, pendingHigh = 0}
        for _, state in ipairs(expanded) do
            local group
            if state.highStar then
                group = "high"
            elseif state.total <= cap + 0.000000001 then
                group = "ordinary"
            else
                local remainingHigh = futureHighMinimum[candidateIndex]
                if remainingHigh == nil or #state.list >= maxItems
                    or state.total + remainingHigh > highStarCap + 0.000000001 then continue end
                group = "pendingHigh"
            end
            -- A potential high-star offer must not evict already legal
            -- ordinary offers from the bounded search (and vice versa).
            local key = string.format("%.7f:%d:%s", state.total, #state.list, group)
            if not unique[key] and counts[group] < width then
                unique[key] = true
                counts[group] += 1
                nextBeam[#nextBeam + 1] = state
            end
        end

        beam =
            nextBeam
    end

    local best, bestCap
    for _, state in ipairs(beam) do
        local allowedCap = state.highStar and highStarCap or cap
        if state.total <= allowedCap + 0.000000001 then
            best, bestCap = state, allowedCap
            break
        end
    end

    if not best then

        return
            {},
            0,
            cap
    end

    return

        best.list,
        best.total,
        bestCap
end


--============================================================
-- OFFER CONTROL
--============================================================

local function addOurItem(uid,attemptRecord,rebuildAccepted)

    if not TradeRemote.Add then
        return false
    end

    local context = Runtime.captureTrade(getTrade())
    local live = Runtime.liveContext(context, true, true)
    if not live or Runtime.tradeInConfirmation(live) then return false, "TRADE_CHANGED" end
    local found = false
    for _, item in ipairs(inventoryItems()) do
        if tostring(itemUID(item)) == tostring(uid) then
            local data = effectiveItemValue(item)
            if not isAllowed(data.name, item) then return false, "OUR ITEM NOT ALLOWED" end
            if not data.known or data.newIgnored or data.estimated or data.value <= 0 then return false, "EXACT SAFE VALUE REQUIRED" end
            if data.value < activeMinItemValue("mine") and not Runtime.bypassOwnMinimum(item, data.name) then return false, "OUR ITEM < MIN VALUE" end
            local reason = DemandPolicy.ownItemReason(item)
            if reason then return false, reason end
            found = true
            break
        end
    end
    if not found then return false, "ITEM NO LONGER IN INVENTORY" end

    if not Runtime.liveContext(context, true, true) then return false, "TRADE_CHANGED" end
    return
        Runtime.invokeRemote(
            TradeRemote.Add,
            {context=context, confirmation=false,attemptRecord=attemptRecord,rebuildAccepted=rebuildAccepted},
            uid
        )
end


local function removeOurItem(uid,rebuildAccepted)

    if not TradeRemote.Remove then
        return false
    end

    local context = Runtime.captureTrade(getTrade())
    if not context or context.auto ~= true then return false, "TRADE_CHANGED" end
    return Runtime.invokeRemote(TradeRemote.Remove,
        {context=context, confirmation=false, prices=false,rebuildAccepted=rebuildAccepted}, uid)
end


local function currentUIDSet(offer)

    local result =
        {}

    for _,
        item in pairs(
            getOfferItems(
                offer
            )
        )
    do

        local uid =
            itemUID(
                item
            )

        if uid then

            result[
                tostring(
                    uid
                )
            ] =
                true
        end
    end

    return result
end


local function rebuildOurOffer(myOffer, desired, expectedTheirSignature)
    local partnerKey = Runtime.partnerKey

    local initial = getTrade()
    local initialMine, initialTheirs, _, initialPartner = getTradeSides(initial)
    if not initialMine or not initialTheirs or not initialPartner then
        return false, "TRADE_CHANGED"
    end
    local initialID = Runtime.tradeID(initial)
    if not initialID then return false, "MISSING_TRADE_ID" end
    local initialPartnerKey = partnerKey(initialPartner)
    local initialPartnerAccepted = Runtime.offerAccepted(initialTheirs)
    local initialGeneration = AutoTradeGeneration
    local initialPrices, initialPolicy = AMVGG.version, Runtime.policySignature()
    local initialNewPolicy = Runtime.newPolicySignature()

    -- Check the operation's trade context after every yield, including remote
    -- replies. An identical incoming offer in another trade is not this build.
    local function contextReason(skipPartnerValueCheck)
        if not Settings.autoTrade or initialGeneration ~= AutoTradeGeneration then
            return "AUTO_DISABLED"
        end
        if not Gui.Parent or not Runtime.alive() then return "GUI_CLOSED" end
        if AMVGG.dataStale or not AMVGG.ready then return "PRICES_UNAVAILABLE" end
        if AMVGG.version ~= initialPrices then return "PRICES_CHANGED" end
        if Runtime.newPolicySignature() ~= initialNewPolicy then return "NEW_POLICY_CHANGED" end
        if Runtime.policySignature() ~= initialPolicy then return "POLICY_CHANGED" end
        local live = getTrade()
        local mine, theirs, _, partner = getTradeSides(live)
        if not mine or not theirs or not partner
            or Runtime.tradeID(live) ~= initialID
            or partnerKey(partner) ~= initialPartnerKey then
            return "TRADE_CHANGED"
        end
        local stage = tostring(live.current_stage or live.stage or live.state or ""):lower()
        if live.confirmation_started == true or live.confirming == true
            or stage:find("confirm", 1, true) then
            return "TRADE_CONFIRMING"
        end
        if Runtime.acceptanceInFlight and Runtime.acceptanceInFlight(live) then return "ACCEPT NOT CANCELLED" end
        if mine.negotiated == true or mine.accepted == true or mine.is_accepted == true then return "OUR_OFFER_ACCEPTED" end
        if expectedTheirSignature ~= nil and offerSignature(theirs) ~= expectedTheirSignature then
            return "THEIR_CHANGED"
        end
        if Runtime.offerAccepted(theirs)~=initialPartnerAccepted then return "PARTNER_ACCEPT_CHANGED" end
        if not skipPartnerValueCheck and Runtime.offerAccepted(theirs) then
            local preserve=Runtime.partnerAcceptedValue(live)
            -- Price/evaluation work can yield. Recheck the original operation
            -- after it returns before either preserving or mutating an offer.
            local changed=contextReason(true)
            if changed then return changed end
            if preserve then return "PARTNER_ACCEPTED_VALID_OFFER" end
        end
        return nil
    end

    local reason = contextReason()
    if reason then return false, reason end
    for _, candidate in ipairs(desired) do
        if not isAllowed(effectiveItemValue(candidate.item).name, candidate.item) then return false, "OUR ITEM NOT ALLOWED" end
        reason = DemandPolicy.ownItemReason(candidate.item)
        if reason then return false, reason end
    end

    local current, wanted = currentUIDSet(myOffer), {}
    for _, candidate in ipairs(desired) do
        if candidate.uid == nil then return false, "MISSING_UID" end
        wanted[tostring(candidate.uid)] = true
    end
    local actionDelay = math.max(0.1, tonumber(Settings.itemActionDelay) or 0.85)
    local settleDelay = math.max(0.25, tonumber(Settings.postRebuildDelay) or 1.25)
    local replicationTimeout = math.clamp(settleDelay * 2, 2, 8)
    local function observe(uid, expected)
        local deadline = os.clock() + replicationTimeout
        for _ = 1, math.ceil(replicationTimeout / 0.1) + 1 do
            local changed = contextReason()
            if changed then return false, changed end
            local mine = getTradeSides(getTrade())
            local actual = currentUIDSet(mine)
            if (actual[tostring(uid)] == true) == expected then return true end
            if os.clock() >= deadline then break end
            Runtime.task.wait(0.1)
        end
        return false, "OFFER_REPLICATION_TIMEOUT"
    end

    for _, item in pairs(getOfferItems(myOffer)) do
        local uid = itemUID(item)
        if uid ~= nil and not wanted[tostring(uid)] then
            Runtime.task.wait(actionDelay)
            reason = contextReason()
            if reason then return false, reason end
            local ok, result = removeOurItem(tostring(uid),initialPartnerAccepted)
            reason = contextReason()
            if reason then return false, reason end
            if not ok or result == false then return false, "REMOVE FAILED" end
            local observed, failure = observe(uid, false)
            if not observed then return false, failure end
        end
    end

    Runtime.task.wait(settleDelay * 0.5)
    reason = contextReason()
    if reason then return false, reason end
    for _, candidate in ipairs(desired) do
        current = currentUIDSet(getTradeSides(getTrade()))
        if not current[tostring(candidate.uid)] then
            Runtime.task.wait(actionDelay)
            reason = contextReason()
            if reason then return false, reason end
            local added, result = addOurItem(candidate.uid,nil,initialPartnerAccepted)
            reason = contextReason()
            if reason then return false, reason end
            if not added or result == false then return false, result or "ADD FAILED" end
            local observed, failure = observe(candidate.uid, true)
            if not observed then return false, failure end
        end
    end
    Runtime.task.wait(settleDelay)
    reason = contextReason()
    if reason then return false, reason end
    local mine = getTradeSides(getTrade())
    local actual = currentUIDSet(mine)
    for uid in pairs(wanted) do if not actual[uid] then return false, "FINAL_OFFER_MISMATCH" end end
    for uid in pairs(actual) do if not wanted[uid] then return false, "FINAL_OFFER_MISMATCH" end end
    return true, nil
end


--============================================================
-- CHAT
--============================================================

local function sendChat(text, expectedContext)
    if not Settings.autoTrade or not Settings.chatRequests or not Runtime.alive() then return false, "CHAT CANCELLED" end
    local generation = AutoTradeGeneration
    local context = expectedContext or (getTrade() and Runtime.captureTrade(getTrade()))
    local function current()
        return Runtime.alive() and Settings.autoTrade and Settings.chatRequests
            and AutoTradeGeneration == generation and (not context or Runtime.liveContext(context, false, false) ~= nil)
            and Runtime.alive() and Settings.autoTrade and Settings.chatRequests and AutoTradeGeneration==generation
    end
    if not current() then return false, "CHAT CANCELLED" end
    local ok, message = Runtime.runBounded(function()
        local channels = TextChatService:FindFirstChild("TextChannels")
        local general = channels and channels:FindFirstChild("RBXGeneral")
        local send=general and general.SendAsync
        if type(send)~="function" or not current() then return nil end
        return send(general,text)
    end, 3, current)
    if not ok then Runtime.lastChatError = tostring(message) return false, Runtime.lastChatError end
    if not current() then return false, "CHAT CANCELLED" end
    local function deliveryStatus()
        local ok,status=pcall(function() return message and message.Status end)
        return ok and status or nil
    end
    local status=deliveryStatus()
    local function pending(value)
        local name=tostring(value):match("([^%.]+)$")
        return name=="Sending" or name=="Unknown" or name=="ModerationTimeout"
    end
    if pending(status) then
        local deadline=os.clock()+3
        for _=1,61 do
            if not current() then return false,"CHAT CANCELLED" end
            status=deliveryStatus()
            if not pending(status) then break end
            if os.clock()>=deadline then break end
            Runtime.task.wait(.05)
        end
    end
    if status==Enum.TextChatMessageStatus.Success then Runtime.lastChatError=nil return true end
    if pending(status) or (message~=nil and status==nil) then
        Runtime.lastChatError="CHAT DELIVERY UNCERTAIN: " .. tostring(status)
    else Runtime.lastChatError=tostring(status or "CHAT UNAVAILABLE") end
    return false,Runtime.lastChatError
end

--============================================================
-- GUI MAIN
--============================================================

setBoot(
    "3/9",
    "BUILDING GUI"
)


if not Runtime.alive() then return end
Gui =
    Instance.new(
        "ScreenGui"
    )

Gui.Name =
    GUI_NAME

Gui.ResetOnSpawn =
    false

Gui.DisplayOrder =
    999999

Gui.Parent =
    GuiParent
Runtime.gui = Gui
Runtime.guiHost = "PlayerGui"
Runtime.guiClosed = false
Runtime.connect(Gui.Destroying, function() Runtime.guiClosed=true Runtime.stop("GUI destroyed") end)


local Main =
    Instance.new(
        "Frame"
    )

Main.Size =
    UDim2.new(
        0.94,
        0,
        0.86,
        0
    )

Main.Position =
    UDim2.new(
        0.03,
        0,
        0.06,
        0
    )

Main.BackgroundColor3 =
    C.BG

Main.BorderSizePixel =
    0

Main.ClipsDescendants =
    true

Main.Parent =
    Gui


corner(
    Main,
    12
)


stroke(
    Main,
    0.15
)


local Top =
    Instance.new(
        "Frame"
    )

Top.Size =
    UDim2.new(
        1,
        0,
        0,
        52
    )

Top.BackgroundColor3 =
    C.TOP

Top.BorderSizePixel =
    0

Top.Parent =
    Main


do
    local ui=Runtime.ui
    local mark=ui.frame(Top,UDim2.fromOffset(32,32),UDim2.fromOffset(14,10),C.ACCENT,10)
    ui.wash(mark,C.ACCENT,Color3.fromRGB(102,183,249))
    for i,h in ipairs({9,17,13}) do
        ui.frame(mark,UDim2.fromOffset(4,h),UDim2.fromOffset(6+(i-1)*8,24-h),C.BG,2)
    end
    ui.brand=label(Top,"Trade Analyzer",UDim2.fromOffset(178,32),UDim2.fromOffset(56,10),Enum.Font.GothamBold,17,C.TEXT)
    ui.version=label(Top,"v"..VERSION,UDim2.fromOffset(72,24),UDim2.fromOffset(202,14),Enum.Font.GothamMedium,11,C.MUTED,Enum.TextXAlignment.Center)
    ui.version.BackgroundTransparency=0
    ui.version.BackgroundColor3=C.PANEL2
    corner(ui.version,8)
    ui.mode=label(Top,"",UDim2.fromOffset(94,28),UDim2.new(1,-156,0,12),Enum.Font.GothamBold,11,C.ACCENT,Enum.TextXAlignment.Center)
    ui.mode.BackgroundTransparency=0
    corner(ui.mode,14)
    local line=ui.frame(Top,UDim2.new(1,0,0,1),UDim2.new(0,0,1,-1),C.EDGE)
    line.BackgroundTransparency=.62
end
local CloseButton=button(Top,"−",UDim2.fromOffset(40,36),UDim2.new(1,-51,0,8))
CloseButton.TextSize=21


--============================================================
-- DRAG
--============================================================

local dragging =
    false

local dragStart
local dragOrigin
local dragInput


Runtime.connect(Top.InputBegan,
    function(input)
        if dragging then return end
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragInput, dragging = input, true

            dragStart =
                input.Position

            dragOrigin =
                Main.Position
        end
    end
)


Runtime.connect(UIS.InputChanged,
    function(input)

        if not dragging then
            return
        end

        if not dragInput then return end
        if dragInput.UserInputType == Enum.UserInputType.Touch then
            if input ~= dragInput then return end
        elseif input.UserInputType ~= Enum.UserInputType.MouseMovement then return end

        local camera =
            workspace.CurrentCamera

        if not camera then
            return
        end

        local viewport=Gui.AbsoluteSize

        local delta =
            input.Position
            - dragStart

        local x =
            dragOrigin.X.Scale
                * viewport.X
            + dragOrigin.X.Offset
            + delta.X

        local y =
            dragOrigin.Y.Scale
                * viewport.Y
            + dragOrigin.Y.Offset
            + delta.Y

        x =
            math.clamp(
                x,
                0,
                math.max(
                    0,
                    viewport.X
                    - Main.AbsoluteSize.X
                )
            )

        y =
            math.clamp(
                y,
                0,
                math.max(
                    0,
                    viewport.Y
                    - Main.AbsoluteSize.Y
                )
            )

        Main.Position =
            UDim2.fromOffset(
                x,
                y
            )
    end
)


Runtime.connect(UIS.InputEnded,
    function(input)

        if input == dragInput then dragging, dragInput = false, nil end
    end
)


--============================================================
-- PAGE SYSTEM
--============================================================

local Sidebar=Runtime.ui.frame(Main,UDim2.new(0,152,1,-52),UDim2.fromOffset(0,52),C.SIDE)
local Content=Runtime.ui.frame(Main,UDim2.new(1,-152,1,-52),UDim2.fromOffset(152,52),C.BG)
Content.ClipsDescendants=true
local Pages,Navigation={},{}
local function createPage(name)
    local page=Runtime.ui.frame(Content,UDim2.fromScale(1,1),UDim2.fromOffset(0,0),C.BG)
    page.Name=name
    page.Visible=false
    Pages[name]=page
    return page
end
local function setPage(name)
    local ui=Runtime.ui
    if not Pages[name] or name==ui.current then return end
    local old=ui.current
    ui.current=name
    for key,page in pairs(Pages) do page.Visible=key==name end
    for key,b in pairs(Navigation) do
        local on=key==name
        ui.ease(b,{BackgroundColor3=on and C.SELECT or C.SIDE,TextColor3=on and C.ACCENT or C.MUTED})
        b.Icon.TextColor3=on and C.ACCENT or C.MUTED
    end
    local target=Navigation[name]
    ui.ease(ui.indicator,{Position=ui.indicatorAt(target)},.22)
    if old then
        local page=Pages[name]
        page.Position=UDim2.fromOffset(0,target.LayoutOrder>Navigation[old].LayoutOrder and 10 or -10)
        ui.ease(page,{Position=UDim2.fromOffset(0,0)},.22)
    end
end
do
    local ui=Runtime.ui
    local tabs={"TRADE","VALUES","UPDATES","LOGS","SETTINGS"}
    local names={"Trade","Values","Updates","Logs","Settings"}
    local icons={"01","02","03","04","05"}
    for i,key in ipairs(tabs) do
        local b=button(Sidebar,names[i],UDim2.fromOffset(130,40),UDim2.fromOffset(10,10))
        b.LayoutOrder=i
        b.BackgroundColor3=C.SIDE
        b.TextSize=13
        local ic=label(b,icons[i],UDim2.fromOffset(28,36),UDim2.fromOffset(5,2),Enum.Font.Code,13,C.MUTED,Enum.TextXAlignment.Center)
        ic.Name="Icon"
        local inset=Instance.new("UIPadding")
        inset.Name="Inset"
        inset.Parent=b
        Navigation[key]=b
        Runtime.connect(b.Activated,function() setPage(key) end)
    end
    ui.indicator=ui.frame(Sidebar,UDim2.fromOffset(3,20),UDim2.fromOffset(0,20),C.ACCENT,2)
    function ui.indicatorAt(b)
        if ui.horizontal then return UDim2.new(b.Position.X.Scale+.1,-12,1,-4) end
        return UDim2.fromOffset(3,b.Position.Y.Offset+10)
    end
    function ui.layout()
        local size=Gui.AbsoluteSize
        if size.X<=0 or size.Y<=0 then return end
        local w=math.min(1090,math.floor(size.X*.96))
        local h=math.min(740,math.floor(size.Y*(size.Y<350 and .99 or .94)))
        Main.Size=UDim2.fromOffset(w,h)
        Main.Position=UDim2.fromOffset(math.floor((size.X-w)/2),math.floor((size.Y-h)/2))
        ui.horizontal=w<540 or h<275
        local rail=ui.horizontal and 0 or (w<780 and 104 or 152)
        local bottom=ui.horizontal and 46 or 0
        Sidebar.Position=ui.horizontal and UDim2.new(0,0,1,-46) or UDim2.fromOffset(0,52)
        Sidebar.Size=ui.horizontal and UDim2.new(1,0,0,46) or UDim2.new(0,rail,1,-52)
        Content.Position=UDim2.fromOffset(rail,52)
        Content.Size=UDim2.new(1,-rail,1,-52-bottom)
        ui.brand.Text=w<365 and "Trade" or "Trade Analyzer"
        ui.version.Visible=w>=450
        for i,key in ipairs(tabs) do
            local b=Navigation[key]
            local icon=rail>=140
            b.Icon.Visible=icon
            b.Text=names[i]
            b.Inset.PaddingLeft=UDim.new(0,icon and 40 or 0)
            b.Icon.Position=UDim2.fromOffset(-35,2)
            b.TextXAlignment=icon and Enum.TextXAlignment.Left or Enum.TextXAlignment.Center
            b.TextSize=ui.horizontal and (w<355 and 10 or 11) or 13
            b.Size=ui.horizontal and UDim2.new(.2,-4,0,38) or UDim2.new(1,-18,0,40)
            b.Position=ui.horizontal and UDim2.new((i-1)/5,2,0,3) or UDim2.fromOffset(9,10+(i-1)*math.clamp(math.floor((h-110)/4),41,49))
        end
        ui.indicator.Size=ui.horizontal and UDim2.fromOffset(24,3) or UDim2.fromOffset(3,20)
        ui.ease(ui.indicator,{Position=ui.indicatorAt(Navigation[ui.current or "TRADE"])},.1)
    end
    Runtime.connect(Gui:GetPropertyChangedSignal("AbsoluteSize"),ui.layout)
    ui.layout()
end

local TradePage=createPage("TRADE")
local TradeStatus=label(TradePage,"WAITING FOR TRADE",UDim2.new(1,-32,0,34),UDim2.fromOffset(16,38),Enum.Font.GothamMedium,12,C.MUTED)
TradeStatus.TextWrapped=true
Runtime.ui.fitStatus(TradeStatus)
local TradeInfo=Runtime.ui.readout(TradePage,148,12)
do
    local ui=Runtime.ui
    local title=ui.title(TradePage,"Live trade")
    local cards={}
    for i,name in ipairs({"YOU","THEM","PROFIT"}) do
        local f=ui.frame(TradePage,UDim2.new(1/3,-16,0,64),UDim2.new((i-1)/3,16-(i-1)*8,0,75),C.PANEL,11)
        local tint=({C.ACCENT,C.PURPLE,C.MUTED})[i]
        ui.wash(f,i==1 and Color3.fromRGB(23,52,58) or i==2 and Color3.fromRGB(42,38,71) or C.PANEL2,C.PANEL)
        stroke(f,.7)
        label(f,name,UDim2.new(1,-20,0,18),UDim2.fromOffset(10,6),Enum.Font.GothamBold,10,tint)
        local n=label(f,"—",UDim2.new(1,-20,0,29),UDim2.fromOffset(10,26),Enum.Font.GothamBold,21,C.TEXT)
        n.TextScaled=true
        local cap=Instance.new("UITextSizeConstraint")
        cap.MaxTextSize=21
        cap.Parent=n
        cards[i]=n
    end
    local empty=label(TradePage,"Offer details will appear here",UDim2.new(1,-42,1,-160),UDim2.fromOffset(21,148),Enum.Font.GothamMedium,13,C.MUTED,Enum.TextXAlignment.Center)
    empty.TextWrapped=true
    function ui.summary(e,partner,notice)
        local ok=e and not e.blocked
        title.Text=partner and ("Trade  /  "..playerName(partner)) or "Live trade"
        empty.Visible=not e and not notice
        if not e then TradeInfo.Parent.CanvasPosition=Vector2.new(0,0) end
        local pct=ok and e.profit
        cards[1].Text=ok and valueText(e.mine.total) or "—"
        cards[2].Text=ok and valueText(e.theirs.total) or "—"
        cards[3].Text=pct and string.format("%+.2f%%",pct) or "—"
        cards[3].TextColor3=pct and (pct<0 and C.RED or e.valid and C.GREEN or C.YELLOW) or C.MUTED
    end
end

-- VALUES PAGE
--============================================================

do -- Values and Updates UI local scope
local ValuesPage=createPage("VALUES")
Runtime.ui.title(ValuesPage,"AMVGG values")
local SearchBox=textBox(ValuesPage,"","Search pets and items…",UDim2.new(1,-28,0,38),UDim2.fromOffset(14,46))
SearchBox.Font=Enum.Font.GothamMedium
SearchBox.TextSize=14
local SearchResult=Runtime.ui.readout(ValuesPage,94,12)
Runtime.connect(SearchBox:GetPropertyChangedSignal("Text"),function()
    SearchResult.Parent.CanvasPosition=Vector2.new(0,0)
end)

function Runtime.rebuildSearch()

    if not AMVGG.ready then

        SearchResult.Text =
            "AMVGG NOT READY"

        return
    end

    local query =
        normalize(
            SearchBox.Text
        )

    local rows =
        {}

    for source,
        database in pairs(
            AMVGG.categories
        )
    do

        for _,
            entry in pairs(
                database
            )
        do

            local name =
                tostring(
                    entry.name
                    or ""
                )

            if
                query == ""
                or normalize(name):
                    find(
                        query,
                        1,
                        true
                    )
            then

                local value
                if not entry.__ambiguous then
                    if source == "pets" then value = getPetValue(entry, "NP")
                    else value = genericValue(entry) end
                end

                rows[
                    #rows + 1
                ] = {

                    name =
                        name,

                    source = source,
                    stale = not Runtime.categoryPriceReady(source),
                    ambiguous = entry.__ambiguous == true,
                    unsupported = not entry.__ambiguous and not Runtime.catalogPriceValid(source, entry),
                    value = value,
                }
            end
        end
    end

    table.sort(
        rows,
        function(a, b)

            return
                (
                    a.value
                    or -999
                )
                >
                (
                    b.value
                    or -999
                )
        end
    )

    local lines =
        {}

    for i = 1,
        math.min(
            #rows,
            100
        )
    do

        local row =
            rows[i]

        lines[
            #lines + 1
        ] =
            row.name
            .. "  ["
            .. row.source
            .. (row.source == "pets" and " • NP" or "")
            .. "]  = "
            .. (row.ambiguous and "UNKNOWN [CONFLICT: NOT USED]" or row.unsupported and "UNKNOWN [UNSUPPORTED: NOT USED]" or valueText(row.value))
            .. (row.stale and " [STALE: UPDATE FAILED]" or "")
    end

    if #lines==0 then lines[1]="No matches. Try a shorter name." end
    SearchResult.Text =
        table.concat(
            lines,
            "\n"
        )
end


Runtime.connect(SearchBox:GetPropertyChangedSignal("Text"),
    function()

        Runtime.task.delay(
            0.15,
            Runtime.rebuildSearch
        )
    end
)


--============================================================
-- UPDATES PAGE
--============================================================

local UpdatesPage=createPage("UPDATES")
Runtime.ui.title(UpdatesPage,"Updates")
local UpdatesText=Runtime.ui.readout(UpdatesPage,54,12)
local RefreshButton=button(UpdatesPage,"Refresh now",UDim2.fromOffset(118,36),UDim2.new(1,-132,0,8))
RefreshButton.BackgroundColor3=C.SELECT
RefreshButton.TextColor3=C.ACCENT

function Runtime.updateStatusPage()

    local lines = {

        "READY = "
        .. tostring(
            AMVGG.ready
        ),

        "LOADING = "
        .. tostring(
            AMVGG.loading
        ),

        "VERSION = "
        .. tostring(
            AMVGG.version
        ),

        "TOTAL = "
        .. tostring(
            AMVGG.total
        ),

        "",
    }

    for _,
        slug in ipairs(
            CATEGORY_URLS
        )
    do

        lines[
            #lines + 1
        ] =
            slug
            .. " = "
            .. tostring(
                AMVGG.counts[
                    slug
                ]
                or 0
            )
    end

    if AMVGG.error then

        lines[
            #lines + 1
        ] =
            ""

        lines[
            #lines + 1
        ] =
            "ERROR = "
            .. AMVGG.error
    end

    for _,slug in ipairs(CATEGORY_URLS) do
        local state=(AMVGG.categoryState or {})[slug]
        if state and state.coverageNote then lines[#lines+1]=slug..": "..state.coverageNote end
    end
    if Runtime.settingsMigrationNotice then lines[#lines+1]=Runtime.settingsMigrationNotice end
    local controller = Runtime.autoController
    if controller then
        local health = type(controller.thread)=="thread" and coroutine.status(controller.thread) or "NOT STARTED"
        lines[#lines+1] = "AUTO WORKER = " .. health .. " / " .. tostring(controller.phase)
        if controller.blocked then lines[#lines+1]="AUTO BLOCKED = "..controller.blocked end
        lines[#lines+1]="GUI HOST = "..tostring(Runtime.guiHost)
        lines[#lines+1] = "AUTO TICKS / RESTARTS = " .. tostring(controller.ticks) .. " / " .. tostring(controller.restarts)
    end
    if Runtime.autoControllerLastError then lines[#lines+1] = "LAST AUTO ERROR = " .. Runtime.autoControllerLastError end
    if Runtime.autoControllerLastTrace then lines[#lines+1]="AUTO ERROR TRACE = "..Runtime.autoControllerLastTrace end
    local storage = Runtime.storageNotice()
    if storage then lines[#lines + 1] = storage end
    UpdatesText.Text =
        table.concat(
            lines,
            "\n"
        )
end


Runtime.connect(RefreshButton.Activated,
    function()

        Runtime.task.spawn(
            function()

                refresh()

                Runtime.requestHistoryUpdate()

                Runtime.updateStatusPage()

                Runtime.rebuildSearch()
            end
        )
    end
)


--============================================================
end -- Values and Updates UI local scope

-- SETTINGS PAGE
--============================================================

local SettingsPage=createPage("SETTINGS")
Runtime.ui.title(SettingsPage,"Settings")
local TestStatus=label(SettingsPage,Settings.autoTrade and "STATUS: STARTING" or "STATUS: OFF",
    UDim2.new(1,-32,0,34),UDim2.fromOffset(16,38),Enum.Font.GothamMedium,12,C.MUTED)
TestStatus.TextWrapped=true
Runtime.ui.fitStatus(TestStatus)
local TestScroll=makeScroll(SettingsPage,UDim2.new(1,-28,1,-127),UDim2.fromOffset(14,115))
TestScroll.ScrollingDirection=Enum.ScrollingDirection.Y
local TestCanvas=Runtime.ui.frame(TestScroll,UDim2.new(1,-8,0,1390),UDim2.fromOffset(0,0),C.PANEL)
TestCanvas.BackgroundTransparency=1
do
    local ui=Runtime.ui
    local motion=button(SettingsPage,"Motion on",UDim2.fromOffset(102,31),UDim2.new(1,-116,0,6))
    Runtime.connect(motion.Activated,function()
        ui.motion=not ui.motion
        motion.Text=ui.motion and "Motion on" or "Motion off"
    end)
    local jumps={0,157,581,978}
    local links={}
    local function highlight()
        local y=TestScroll.CanvasPosition.Y
        local last=math.max(1,TestScroll.AbsoluteCanvasSize.Y-TestScroll.AbsoluteWindowSize.Y)
        local active=1
        for i,offset in ipairs(jumps) do
            if y>=math.min(last,offset)-2 and (last>2 or i==1) then active=i end
        end
        if ui.section==active then return end
        ui.section=active
        for i,b in ipairs(links) do
            ui.ease(b,{BackgroundColor3=i==active and C.SELECT or C.PANEL,TextColor3=i==active and C.ACCENT or C.MUTED},.13)
        end
    end
    for i,name in ipairs({"General","Timers","Filters","Advanced"}) do
        local b=button(SettingsPage,name,UDim2.new(.25,-12,0,34),UDim2.new((i-1)*.25,14-(i-1)*5,0,74))
        b.TextSize=11
        b.TextScaled=true
        local cap=Instance.new("UITextSizeConstraint")
        cap.MaxTextSize=11
        cap.Parent=b
        links[i]=b
        Runtime.connect(b.Activated,function()
            local maxY=math.max(0,TestScroll.AbsoluteCanvasSize.Y-TestScroll.AbsoluteWindowSize.Y)
            ui.ease(TestScroll,{CanvasPosition=Vector2.new(0,math.min(maxY,jumps[i]))},.23)
        end)
    end
    Runtime.connect(TestScroll:GetPropertyChangedSignal("CanvasPosition"),highlight)
    Runtime.connect(TestScroll:GetPropertyChangedSignal("AbsoluteWindowSize"),highlight)
    Runtime.connect(TestScroll:GetPropertyChangedSignal("AbsoluteCanvasSize"),highlight)
    highlight()
end

local AutoToggle =
    button(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            36
        ),

        UDim2.fromOffset(
            10,
            10
        )
    )

do
    local ui=Runtime.ui
    local track=ui.frame(AutoToggle,UDim2.fromOffset(42,22),UDim2.new(1,-53,.5,-11),C.SLOT,11)
    local knob=ui.frame(track,UDim2.fromOffset(16,16),UDim2.fromOffset(3,3),C.TEXT,8)
    AutoToggle.TextXAlignment=Enum.TextXAlignment.Left
    function ui.switch(on)
        if ui.lastSwitch==on then return end
        ui.lastSwitch=on
        ui.ease(track,{BackgroundColor3=on and C.ACCENT or C.EDGE})
        ui.ease(knob,{Position=UDim2.fromOffset(on and 23 or 3,3),BackgroundColor3=on and C.BG or C.TEXT},.2)
    end
    label(TestCanvas,"Device settings  /  Same workspace  /  2s sync",
        UDim2.new(1,-24,0,30),UDim2.fromOffset(10,1605),Enum.Font.GothamMedium,11,C.MUTED).TextWrapped=true
    label(TestCanvas,Runtime.settingsJournalPrefix.."*.json",
        UDim2.new(1,-24,0,40),UDim2.fromOffset(10,1636),Enum.Font.Code,11,C.MUTED).TextWrapped=true
end

local function renderModes()

    AutoToggle.Text =
        "    AUTO TRADE: "
        .. (
            Settings.autoTrade
            and "ON"
            or "OFF"
        )

    Runtime.ui.switch(Settings.autoTrade)
    local badge=Runtime.ui.mode
    badge.Text=Settings.autoTrade and "AUTO ON" or "AUTO OFF"
    badge.BackgroundColor3=Settings.autoTrade and C.SELECT or C.PANEL2
    badge.TextColor3=Settings.autoTrade and C.ACCENT or C.MUTED
    AutoToggle.BackgroundColor3=badge.BackgroundColor3
    AutoToggle.TextColor3=Settings.autoTrade and C.ACCENT or C.TEXT
end
Runtime.registerSettingsUI(renderModes)


Runtime.connect(AutoToggle.Activated,
    function()

        Settings.autoTrade =
            not Settings.autoTrade

        if not Settings.autoTrade then Runtime.disableAutomation() end

        if Settings.autoTrade then
            Runtime.retryPermissionAfterEnable()
            -- Real AUTO TRADE is always strict. The old estimated-value
            -- multipliers are useful only for rough display.
            Settings.blockEstimated = true
        end

        saveSettings()

        Runtime.refreshSettingsUI()
    end
)


renderModes()


-- All Auto Trade controls live inside SETTINGS.
label(
    TestCanvas,
    "AUTO TRADE SETTINGS",

    UDim2.new(
        1,
        -24,
        0,
        24
    ),

    UDim2.fromOffset(
        12,
        54
    ),

    Enum.Font.GothamBold,
    10,
    C.ACCENT
)


local TestEstimatedToggle =
    button(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            22
        ),

        UDim2.fromOffset(
            10,
            82
        )
    )


local function renderTestEstimated()
    TestEstimatedToggle.Text = "PRICES: EXACT AMVGG ONLY"
    TestEstimatedToggle.Active, TestEstimatedToggle.AutoButtonColor = false, false
end
renderTestEstimated()

local AllowEstimatedOwnPetsToggle = button(TestCanvas, "UNKNOWN PRICES: BLOCKED",
    UDim2.new(1, -24, 0, 22), UDim2.fromOffset(10, 108))
AllowEstimatedOwnPetsToggle.Active, AllowEstimatedOwnPetsToggle.AutoButtonColor = false, false

local function settingInput(title,value,y)
    local caption=label(TestCanvas,title,UDim2.new(.58,-18,0,30),UDim2.fromOffset(12,y),Enum.Font.GothamMedium,11,C.TEXT)
    caption.TextWrapped=true
    return textBox(TestCanvas,value,"",UDim2.new(.42,-18,0,30),UDim2.new(.58,6,0,y))
end

local RefreshMinutesInput =
    settingInput(
        "AMVGG REFRESH MINUTES",
        Settings.refreshMinutes,
        164
    )


local ProfitInput =
    settingInput(
        "MIN PROFIT % (MANUAL)",
        Settings.minProfitPercent,
        202
    )


local AddTimeoutInput =
    settingInput(
        "ASK ADD TIMEOUT",
        Settings.addTimeout,
        240
    )


local FirstTimeoutInput =
    settingInput(
        "FIRST ITEM TIMEOUT",
        Settings.firstItemTimeout,
        278
    )


local RequestTimeoutInput =
    settingInput(
        "REQUEST TIMEOUT",
        Settings.requestTimeout,
        316
    )


local CooldownInput =
    settingInput(
        "PLAYER COOLDOWN",
        Settings.playerCooldown,
        354
    )


local NewHoursInput =
    settingInput(
        "NEW ITEM HOURS",
        Settings.newItemHours,
        392
    )


local ItemActionDelayInput =
    settingInput(
        "ITEM ACTION DELAY",
        Settings.itemActionDelay,
        430
    )


local ShowcaseDelayInput =
    settingInput(
        "SHOWCASE DELAY",
        Settings.showcaseDelay,
        468
    )


local PreAcceptDelayInput =
    settingInput(
        "PRE ACCEPT DELAY",
        Settings.preAcceptDelay,
        506
    )


local PostRebuildDelayInput =
    settingInput(
        "POST REBUILD WAIT",
        Settings.postRebuildDelay,
        544
    )


local function bindNumber(
    input,
    key,
    min,
    max
)

    Runtime.registerSettingsUI(function()
        local ok,focused=pcall(function() return input:IsFocused() end)
        if not ok or not focused then input.Text=tostring(Settings[key]) end
    end)
    Runtime.connect(input.FocusLost,
        function()

            local value =
                num(
                    input.Text
                )

            if not value then

                input.Text =
                    tostring(
                        Settings[key]
                    )

                return
            end

            Settings[key] = Runtime.numberValue(key, value, min, max)

            input.Text =
                tostring(
                    Settings[key]
                )

            saveSettings()
        end
    )
end


bindNumber(
    RefreshMinutesInput,
    "refreshMinutes",
    1,
    120
)


bindNumber(
    ProfitInput,
    "minProfitPercent",
    0,
    500
)


bindNumber(
    AddTimeoutInput,
    "addTimeout",
    5,
    300
)


bindNumber(
    FirstTimeoutInput,
    "firstItemTimeout",
    5,
    180
)


bindNumber(
    RequestTimeoutInput,
    "requestTimeout",
    5,
    90
)


bindNumber(
    CooldownInput,
    "playerCooldown",
    10,
    7200
)


bindNumber(
    NewHoursInput,
    "newItemHours",
    1,
    168
)


bindNumber(
    ItemActionDelayInput,
    "itemActionDelay",
    0.1,
    5
)


bindNumber(
    ShowcaseDelayInput,
    "showcaseDelay",
    0,
    30
)


bindNumber(
    PreAcceptDelayInput,
    "preAcceptDelay",
    0,
    20
)


bindNumber(
    PostRebuildDelayInput,
    "postRebuildDelay",
    0.25,
    10
)


--============================================================
-- MIN ITEM VALUE FILTERS
--============================================================

local MinValueModeToggle =
    button(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            36
        ),

        UDim2.fromOffset(
            10,
            589
        )
    )


local MyMinValueInput =
    settingInput(
        "MY MIN ITEM VALUE",
        Settings.myMinItemValue,
        633
    )


local TheirMinValueInput =
    settingInput(
        "THEIR MIN ITEM VALUE",
        Settings.theirMinItemValue,
        671
    )


local AllMinValueInput =
    settingInput(
        "ALL MIN ITEM VALUE",
        Settings.allMinItemValue,
        709
    )


local MinValueStatus =
    label(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            42
        ),

        UDim2.fromOffset(
            12,
            747
        ),

        Enum.Font.Code,
        9,
        C.ACCENT
    )

MinValueStatus.TextWrapped = true
MinValueStatus.TextYAlignment = Enum.TextYAlignment.Top


local function renderMinValueMode()

    MinValueModeToggle.Text =
        "MIN VALUE MODE: "
        .. tostring(
            Settings.minValueMode
        )

    MinValueModeToggle.BackgroundColor3 =
        Settings.minValueMode == "ALL"
        and Color3.fromRGB(
            40,
            105,
            70
        )
        or C.PANEL2

    MinValueStatus.Text =
        "ACTIVE FILTER • MY >= "
        .. valueText(
            activeMinItemValue("mine")
        )
        .. " • THEIR >= "
        .. valueText(
            activeMinItemValue("theirs")
        )
end
Runtime.registerSettingsUI(renderMinValueMode)


Runtime.connect(MinValueModeToggle.Activated,
    function()

        Settings.minValueMode =
            Settings.minValueMode == "ALL"
            and "SEPARATE"
            or "ALL"

        saveSettings()
        renderMinValueMode()
    end
)


bindNumber(
    MyMinValueInput,
    "myMinItemValue",
    0.0005,
    1000
)

bindNumber(
    TheirMinValueInput,
    "theirMinItemValue",
    0.0005,
    1000
)

bindNumber(
    AllMinValueInput,
    "allMinItemValue",
    0.0005,
    1000
)

-- Refresh the active-filter text immediately after a numeric edit.
for _, input in ipairs({
    MyMinValueInput,
    TheirMinValueInput,
    AllMinValueInput,
}) do
    Runtime.connect(input.FocusLost,
        function()
            Runtime.task.defer(renderMinValueMode)
        end
    )
end

renderMinValueMode()


label(TestCanvas,"ALLOWED ITEMS • English names; blank = all",UDim2.new(1,-24,0,28),
    UDim2.fromOffset(12,791),Enum.Font.GothamBold,10,C.MUTED).TextWrapped=true


local AllowedInput =
    textBox(
        TestCanvas,

        Settings.allowedItems,

        "Frost Dragon, Owl, Turtle...",

        UDim2.new(
            1,
            -30,
            0,
            60
        ),

        UDim2.fromOffset(
            12,
            821
        )
    )


AllowedInput.MultiLine =
    true

AllowedInput.TextWrapped =
    true


Runtime.registerSettingsUI(function()
    local ok,focused=pcall(function() return AllowedInput:IsFocused() end)
    if not ok or not focused then AllowedInput.Text=Settings.allowedItems end
    AllowedInput.TextColor3 = normalize(Settings.allowedItems)=="" and not Settings.allowedItems:match("^%s*$") and C.RED or C.TEXT
end)
Runtime.connect(AllowedInput.FocusLost,
    function()

        Settings.allowedItems =
            AllowedInput.Text

        saveSettings()
        Runtime.refreshSettingsUI()
    end
)


local ChatToggle =
    button(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            36
        ),

        UDim2.fromOffset(
            10,
            893
        )
    )


local ScanInventory =
    button(
        TestCanvas,
        "SCAN INVENTORY",

        UDim2.new(
            1,
            -24,
            0,
            36
        ),

        UDim2.fromOffset(
            10,
            937
        )
    )


local function renderChat()

    ChatToggle.Text =
        "CHAT REQUEST: "
        .. (
            Settings.chatRequests
            and "ON"
            or "OFF"
        )
end
Runtime.registerSettingsUI(renderChat)


Runtime.connect(ChatToggle.Activated,
    function()

        Settings.chatRequests =
            not Settings.chatRequests

        saveSettings()

        renderChat()
    end
)


renderChat()


local TestLogs =
    {}


local function testLog(...)

    local parts =
        {}

    for index,
        value in ipairs(
            {...}
        )
    do

        parts[index] =
            tostring(
                value
            )
    end

    local text =
        table.concat(
            parts,
            " "
        )

    TestLogs[
        #TestLogs + 1
    ] =
        os.date(
            "%H:%M:%S"
        )
        .. " "
        .. text

    if #TestLogs > 80 then

        table.remove(
            TestLogs,
            1
        )
    end

    print(
        "[AUTO]",
        text
    )
end

--============================================================
-- ESTIMATED PET DEBUG
--============================================================

local function dumpEstimatedEntry(prefix, row)

    if
        type(row) ~= "table"
        or type(row.data) ~= "table"
        or row.data.estimated ~= true
    then
        return
    end

    local raw = row.raw
    local entry, source = findAMVGG(raw)

    testLog(
        prefix,
        row.data.name,
        getVariant(raw),
        "ESTIMATED • SOURCE=",
        tostring(source or "?")
    )

    if type(entry) ~= "table" then
        testLog("  RAW ENTRY MISSING")
        return
    end

    local fields = {}

    for key, value in pairs(entry) do
        local numberValue = tonumber(value)

        if numberValue ~= nil then
            fields[#fields + 1] =
                tostring(key)
                .. "="
                .. valueText(numberValue)
        end
    end

    table.sort(fields)

    if #fields == 0 then
        testLog("  RAW NUMERIC FIELDS: none")
        return
    end

    -- Split the raw AMVGG fields so the phone log stays readable.
    local batch = {}

    for index, text in ipairs(fields) do
        batch[#batch + 1] = text

        if #batch >= 4 or index == #fields then
            testLog(
                "  RAW",
                table.concat(batch, " | ")
            )
            batch = {}
        end
    end
end



local LogBox
do
    local page=createPage("LOGS")
    Runtime.ui.title(page,"Activity")
    LogBox=Runtime.ui.readout(page,52,12)
    local follow=button(page,"Follow on",UDim2.fromOffset(104,32),UDim2.new(1,-118,0,7))
    local scroll=LogBox.Parent
    local function bottom()
        if Runtime.ui.follow then
            scroll.CanvasPosition=Vector2.new(0,math.max(0,scroll.AbsoluteCanvasSize.Y-scroll.AbsoluteWindowSize.Y))
        end
    end
    Runtime.ui.follow=true
    Runtime.connect(scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"),bottom)
    Runtime.connect(page:GetPropertyChangedSignal("Visible"),bottom)
    Runtime.connect(follow.Activated,function()
        Runtime.ui.follow=not Runtime.ui.follow
        follow.Text=Runtime.ui.follow and "Follow on" or "Follow off"
        follow.TextColor3=Runtime.ui.follow and C.ACCENT or C.MUTED
        bottom()
    end)
end

-- Safety/server timing controls added in V11.7.11.
local SecondConfirmDelayInput =
    settingInput(
        "SECOND CONFIRM DELAY",
        Settings.secondConfirmDelay,
        1304
    )

local PlazaHopMinutesInput =
    settingInput(
        "PLAZA HOP MINUTES (0=OFF)",
        Settings.plazaHopMinutes,
        1342
    )

bindNumber(
    SecondConfirmDelayInput,
    "secondConfirmDelay",
    0,
    60
)

bindNumber(
    PlazaHopMinutesInput,
    "plazaHopMinutes",
    0,
    180
)

do
    local PartnerRebuildDelayInput =
        settingInput(
            "PARTNER REBUILD DELAY",
            Settings.partnerRebuildDelay,
            1380
        )

    bindNumber(
        PartnerRebuildDelayInput,
        "partnerRebuildDelay",
        0,
        60
    )
end

do
    local UnknownBlockTimeoutInput =
        settingInput(
            "UNKNOWN BLOCK TIMEOUT",
            Settings.unknownBlockTimeout,
            1418
        )

    bindNumber(
        UnknownBlockTimeoutInput,
        "unknownBlockTimeout",
        5,
        300
    )
end

local UnwantedIncomingToggle =
    button(
        TestCanvas,
        "",

        UDim2.new(
            1,
            -24,
            0,
            36
        ),

        UDim2.fromOffset(
            10,
            1462
        )
    )

local function renderUnwantedIncoming()

    UnwantedIncomingToggle.Text =
        "THEIR LISTED PETS NEED F/R: "
        .. (
            Settings.excludeUnwantedIncomingNoPotion
            and "ON"
            or "OFF"
        )

    UnwantedIncomingToggle.BackgroundColor3 =
        Settings.excludeUnwantedIncomingNoPotion
        and Color3.fromRGB(
            40,
            105,
            70
        )
        or C.PANEL2
end
Runtime.registerSettingsUI(renderUnwantedIncoming)

Runtime.connect(UnwantedIncomingToggle.Activated,
    function()

        Settings.excludeUnwantedIncomingNoPotion =
            not Settings.excludeUnwantedIncomingNoPotion

        saveSettings()
        renderUnwantedIncoming()
    end
)

renderUnwantedIncoming()


do
    local ItemMinimumWinInput = settingInput(
        "ITEM MINIMUM WIN %", Settings.itemMinimumWinPercent, 1506
    )
    bindNumber(ItemMinimumWinInput, "itemMinimumWinPercent", 0, 500)
end

do
    local RouteToggle = button(TestCanvas, "", UDim2.new(1,-24,0,36), UDim2.fromOffset(10,1556))
    local function renderRoute()
        RouteToggle.Text = "AUTO PLAZA / SERVER HOP: " .. (not Settings.plazaAutoRoute and "OFF"
            or Settings.autoTrade and "ON" or "PAUSED (AUTO TRADE OFF)")
        RouteToggle.BackgroundColor3 = Settings.plazaAutoRoute and Settings.autoTrade
            and Color3.fromRGB(40,105,70) or C.PANEL2
    end
    Runtime.registerSettingsUI(renderRoute)
    Runtime.connect(RouteToggle.Activated, function()
        Settings.plazaAutoRoute = not Settings.plazaAutoRoute
        if not Settings.plazaAutoRoute and Runtime.cancelPlazaRouting then Runtime.cancelPlazaRouting() end
        saveSettings()
        renderRoute()
    end)
    renderRoute()
end
-- The old inline log occupied 315 pixels. All controls retain their bindings.
for _,v in ipairs(TestCanvas:GetChildren()) do
    if v:IsA("GuiObject") and v.Position.Y.Offset>=1304 then
        v.Position=v.Position-UDim2.fromOffset(0,315)
    end
end

local function setTestStatus(
    text,
    color
)

    TestStatus.Text =
        "STATUS: "
        .. tostring(
            text
        )

    TestStatus.TextColor3 =
        color
        or C.MUTED
end



--============================================================
-- ADOPT ME TRADING PLAZA ROUTER / SERVER HOP
--
-- Adapted from the user's multi-clone PS99 server-hop pattern:
--   • discover Trading Plaza places inside the CURRENT Adopt Me universe
--   • normal server -> route to Trading Plaza
--   • Trading Plaza -> new public Plaza server every N minutes
--   • disjoint clone slots and separate per-account visit history
--   • helper locals are isolated in a do-scope to avoid Luau local-limit compile failure
--============================================================

local PlazaRouter

do

local PLAZA_HOP_SETTINGS = {

    SharedFile = "ADOPTME_PLAZA_" .. tostring(LocalPlayer.UserId) .. ".json",

    RecentServerMemory =
        3600,

    ActiveServerTimeout =
        180,

    HeartbeatSeconds =
        25,

    RetrySeconds =
        30,

    MaxPages =
        5,
}

-- Current Adopt Me Trading Hub place. Dynamic universe discovery is still
-- used, but this hard fallback keeps the router alive when Roblox API HTTP
-- is blocked by the executor.
local KNOWN_TRADING_HUB_PLACE_ID =
    132388544979740


PlazaRouter = {

    readyForTrading =
        not (Settings.autoTrade and Settings.plazaAutoRoute),

    currentIsPlaza =
        false,

    currentPlazaPlaceId =
        nil,

    plazaPlaces =
        {},

    lastClassification =
        0,

    teleporting =
        false,
}


do
    local slot,count=tonumber(ENV.AMVGG_PLAZA_CLONE_SLOT),tonumber(ENV.AMVGG_PLAZA_CLONE_COUNT)
    PlazaRouter.explicitCloneSlots=slot~=nil or count~=nil
    PlazaRouter.cloneSlot,PlazaRouter.cloneCount=slot or 1,count or 1
    PlazaRouter.slotValid=PlazaRouter.cloneSlot%1==0 and PlazaRouter.cloneCount%1==0
        and PlazaRouter.cloneCount>=1 and PlazaRouter.cloneCount<=64
        and PlazaRouter.cloneSlot>=1 and PlazaRouter.cloneSlot<=PlazaRouter.cloneCount
end

function PlazaRouter.ownsServer(serverId)
    if not PlazaRouter.slotValid then return false end
    local hash = 0
    for index = 1, #serverId do hash = (hash * 31 + string.byte(serverId, index)) % 2147483647 end
    return hash % PlazaRouter.cloneCount + 1 == PlazaRouter.cloneSlot
end

local PLAZA_CLONE_ID =
    tostring(
        LocalPlayer.UserId
    )
    .. "_"
    .. tostring(
        math.random(
            100000,
            999999
        )
    )


local function plazaLog(...)

    local parts =
        {}

    for index,
        value in ipairs(
            {...}
        )
    do

        parts[index] =
            tostring(
                value
            )
    end

    local message =
        table.concat(
            parts,
            " "
        )

    print(
        "[PLAZA ROUTER]",
        message
    )

    testLog(
        "PLAZA",
        message
    )
end


local function newPlazaDatabase()

    return {
        Active = {},
        Visited = {},
    }
end


function PlazaRouter.copyHistory(data)
    if type(data) ~= "table" then return nil end
    local copy = newPlazaDatabase()
    for id, value in pairs(data.Active) do
        copy.Active[id] = type(value) == "table" and shallowCopy(value) or value
    end
    for id, value in pairs(data.Visited) do copy.Visited[id] = value end
    return copy
end

-- Each heartbeat is immutable and names its expiry. A corrupt expired client
-- is skipped without decoding its body. Keep only two revisions per owner.
local savedClientID=ENV.__AM_ANALYZER_DEVICE_CLIENT_ID
PlazaRouter.deviceClientID=type(savedClientID)=="string" and #savedClientID==32
    and savedClientID:match("^[a-f0-9]+$") and savedClientID or Runtime.newDeviceRecordID()
ENV.__AM_ANALYZER_DEVICE_CLIENT_ID=PlazaRouter.deviceClientID
PlazaRouter.deviceLeaseSerial=0
PlazaRouter.invalidLegacyClients={}

function PlazaRouter.leaseMetadata(path)
    local name=type(path)=="string" and path:gsub("\\","/"):match("([^/]+)$")
    if not name then return nil end
    local owner,serial,expires,nonce=name:match("^am_trade_plaza_v71_([a-f0-9]+)_(%d+)_(%d+)_([a-f0-9]+)%.json$")
    if owner and #owner==32 and #nonce==32 and num(serial) and num(expires) then
        return {owner=owner,serial=tonumber(serial),expires=tonumber(expires),path=path,name=name}
    end
    owner=name:match("^am_trade_plaza_client_([a-f0-9]+)%.json$")
    if owner and #owner==32 then return {owner=owner,legacy=true,path=path,name=name} end
end

function PlazaRouter.revokeReservation(target)
    if not target or not target.JobId then return end
    local owned = (PlazaRouter.reservations or {})[target.JobId] or target
    if target.reservation and owned.reservation and target.reservation~=owned.reservation then
        if PlazaRouter.pendingReservationReleases then
            PlazaRouter.pendingReservationReleases[target.JobId.."\0"..tostring(target.reservation)]=nil
        end
        return nil
    end
    PlazaRouter.revokedReservations=PlazaRouter.revokedReservations or {}
    PlazaRouter.pendingReservationReleases=PlazaRouter.pendingReservationReleases or {}
    local releaseKey=owned.JobId.."\0"..tostring(owned.reservation or "")
    PlazaRouter.pendingReservationReleases[releaseKey]=owned
    local tokens=PlazaRouter.revokedReservations[owned.JobId] or {}
    tokens[tostring(owned.reservation or "")]=true
    PlazaRouter.revokedReservations[owned.JobId]=tokens
    PlazaRouter.deviceLeaseGeneration=(PlazaRouter.deviceLeaseGeneration or 0)+1
    if PlazaRouter.reservations then PlazaRouter.reservations[target.JobId]=nil end
    if PlazaRouter.preparedTarget and PlazaRouter.preparedTarget.JobId==owned.JobId
        and PlazaRouter.preparedTarget.reservation==owned.reservation then PlazaRouter.preparedTarget=nil end
    return owned,releaseKey
end

function PlazaRouter.reservationRevoked(target)
    local tokens=target and PlazaRouter.revokedReservations and PlazaRouter.revokedReservations[target.JobId]
    return tokens and tokens[tostring(target.reservation or "")]~=nil or false
end

function PlazaRouter.touchDeviceClient(target)
    local clear=target==false
    if clear then
        PlazaRouter.deviceLeaseGeneration=(PlazaRouter.deviceLeaseGeneration or 0)+1
        target=nil
    else
        target=target or PlazaRouter.preparedTarget or (PlazaRouter.pendingTeleport and PlazaRouter.pendingTeleport.target)
        if not target then local _,reserved=next(PlazaRouter.reservations or {}) target=reserved end
    end
    if PlazaRouter.reservationRevoked(target) then target=nil end
    local leaseGeneration=PlazaRouter.deviceLeaseGeneration or 0
    local prior=PlazaRouter.deviceLeaseSerial or 0
    -- A restarted script reuses its client ID. Resume beyond its last lease
    -- even within the same second or after a wall-clock correction.
    for _,old in pairs(listfiles("")) do
        local meta=PlazaRouter.leaseMetadata(old)
        if meta and meta.owner==PlazaRouter.deviceClientID and meta.serial then prior=math.max(prior,meta.serial) end
    end
    if leaseGeneration~=(PlazaRouter.deviceLeaseGeneration or 0) or PlazaRouter.reservationRevoked(target) then target=nil end
    local serial=math.max(prior+1,(PlazaRouter.deviceLeaseSerial or 0)+1,os.time()*1000)
    PlazaRouter.deviceLeaseSerial=serial
    local expires=os.time()+PLAZA_HOP_SETTINGS.ActiveServerTimeout
    local path="am_trade_plaza_v71_"..PlazaRouter.deviceClientID.."_"..string.format("%.0f",serial)
        .."_"..tostring(expires).."_"..Runtime.newDeviceRecordID()..".json"
    local lease={format=71,owner=PlazaRouter.deviceClientID,account=tostring(LocalPlayer.UserId),time=os.time(),
        serial=serial,expires=expires,current=PlazaRouter.currentIsPlaza and tostring(game.JobId or "") or "",
        reserved=target and target.JobId or "",reservation=target and target.reservation or ""}
    local encoded=HttpService:JSONEncode(lease)
    writefile(path,encoded)
    assert(readfile(path)==encoded,"CLIENT LEASE NOT VERIFIED")
    PlazaRouter.deviceLeaseSerial=math.max(PlazaRouter.deviceLeaseSerial or 0,serial)
    local previous=PlazaRouter.deviceClientFile
    if not PlazaRouter.deviceLease or serial>=(PlazaRouter.deviceLease.serial or 0) then
        PlazaRouter.deviceLease,PlazaRouter.deviceClientFile=lease,path
    end
    if type(delfile)=="function" then
        for _,old in pairs(listfiles("")) do
            local meta=PlazaRouter.leaseMetadata(old)
            if meta and meta.owner==PlazaRouter.deviceClientID and old~=path and old~=previous
                and (meta.legacy or meta.serial<serial) then pcall(delfile,old) end
        end
    end
    return true
end

function PlazaRouter.readDeviceClients()
    assert(type(listfiles)=="function","CLONE COORDINATION REQUIRES LISTFILES")
    local latest,legacy={},{}
    for _,path in pairs(listfiles("")) do
        local meta=PlazaRouter.leaseMetadata(path)
        if meta then
            if meta.legacy then legacy[#legacy+1]=meta
            elseif meta.expires<os.time() then
                if type(delfile)=="function" then pcall(delfile,path) end
            else
                local old=latest[meta.owner]
                if not old or meta.serial>old.serial or meta.serial==old.serial and meta.path>old.path then latest[meta.owner]=meta end
            end
        end
    end
    local peers,owners={},{}
    for owner,meta in pairs(latest) do
        local ok,lease=pcall(function() return HttpService:JSONDecode(readfile(meta.path)) end)
        assert(ok and type(lease)=="table" and lease.format==71 and lease.owner==owner and lease.serial==meta.serial
            and lease.expires==meta.expires and num(lease.time) and lease.time<=os.time()+60
            and lease.expires<=lease.time+PLAZA_HOP_SETTINGS.ActiveServerTimeout
            and type(lease.current)=="string" and type(lease.reserved)=="string" and type(lease.reservation)=="string",
            "ACTIVE CLIENT LEASE INCOMPLETE")
        peers[owner],owners[#owners+1]=lease,owner
    end
    local unreadableLegacy=false
    for _,meta in ipairs(legacy) do
        if not peers[meta.owner] then
            local ok,text=pcall(readfile,meta.path)
            local decoded,lease=false,nil
            if ok and type(text)=="string" then decoded,lease=pcall(HttpService.JSONDecode,HttpService,text) end
            if decoded and type(lease)=="table" and lease.owner==meta.owner and num(lease.time)
                and type(lease.current)=="string" and type(lease.reserved)=="string" then
                if lease.time<=os.time()+60 and os.time()-lease.time<=PLAZA_HOP_SETTINGS.ActiveServerTimeout then
                    peers[meta.owner],owners[#owners+1]=lease,meta.owner
                end
            elseif isfile(meta.path) then
                local prior=PlazaRouter.invalidLegacyClients[meta.path]
                if not prior or prior.text~=text then prior={text=text,since=os.clock()} PlazaRouter.invalidLegacyClients[meta.path]=prior end
                if os.clock()-prior.since<=PLAZA_HOP_SETTINGS.ActiveServerTimeout then unreadableLegacy=true end
            end
        end
    end
    assert(not unreadableLegacy,"UNREADABLE LEGACY CLIENT; WAITING FOR EXPIRY")
    if not PlazaRouter.explicitCloneSlots then
        table.sort(owners)
        PlazaRouter.cloneCount,PlazaRouter.slotValid=#owners,false
        for slot,owner in ipairs(owners) do
            if owner==PlazaRouter.deviceClientID then PlazaRouter.cloneSlot,PlazaRouter.slotValid=slot,true end
        end
    end
    return peers
end

function PlazaRouter.deviceReservationValid(target)
    if not target or not target.JobId or not target.reservation or PlazaRouter.reservationRevoked(target) then return false end
    local peers=PlazaRouter.readDeviceClients()
    local mine=peers[PlazaRouter.deviceClientID]
    if not mine or mine.reserved~=target.JobId or mine.reservation~=target.reservation then return false end
    -- No preemption by GUID: even the lexicographically first client must
    -- back out if anyone else has a live claim on this destination.
    for owner,lease in pairs(peers) do
        if owner~=PlazaRouter.deviceClientID and (lease.current==target.JobId or lease.reserved==target.JobId) then return false end
    end
    return true
end

function PlazaRouter.clearDeviceReservation(owned)
    local lease=PlazaRouter.deviceLease
    if lease and lease.reserved==owned.JobId and lease.reservation==owned.reservation then
        if PlazaRouter.preparedTarget and PlazaRouter.preparedTarget.reservation==owned.reservation then PlazaRouter.preparedTarget=nil end
        return PlazaRouter.touchDeviceClient(false)
    end
    return true
end


function PlazaRouter.historyError(message, kind)
    PlazaRouter.historyErrors = PlazaRouter.historyErrors or {}
    PlazaRouter.historyErrors[kind or "write"] = message
    if message then PlazaRouter.historyFailureEpoch = (PlazaRouter.historyFailureEpoch or 0) + 1 end
    PlazaRouter.storageError = PlazaRouter.historyErrors.read or PlazaRouter.historyErrors.write
    Runtime.storageIssue(PLAZA_HOP_SETTINGS.SharedFile, PlazaRouter.storageError)
end

local function loadPlazaDatabase()
    local path = PLAZA_HOP_SETTINGS.SharedFile
    Runtime.fileSchemas[path] = function(data)
        return type(data.Active) == "table" and type(data.Visited) == "table"
    end
    local data, status = loadJSON(path)
    if status == "ERROR" then
        PlazaRouter.historyReadFailed = true
        PlazaRouter.historyError("HISTORY READ FAILED: " .. tostring(Runtime.storageErrors[path]):sub(1, 140), "read")
        return PlazaRouter.copyHistory(PlazaRouter.historyCache), "ERROR"
    end
    if status == "MISSING" then data = newPlazaDatabase() end
    local peers=PlazaRouter.readDeviceClients()
    for owner,lease in pairs(peers) do
        if owner~=PlazaRouter.deviceClientID then
            for _,job in ipairs({lease.current,lease.reserved}) do
                if job~="" then data.Active[job]={Owner=owner,Time=lease.time,DeviceLease=true} end
            end
        end
    end
    PlazaRouter.historyReadFailed = false
    PlazaRouter.historyError(nil, "read")
    PlazaRouter.historyCache = PlazaRouter.copyHistory(data)
    return data, status
end

local function savePlazaDatabase(data)
    if PlazaRouter.historyReadFailed then return false end
    local path = PLAZA_HOP_SETTINGS.SharedFile
    Runtime.fileSchemas[path] = function(value)
        return type(value.Active) == "table" and type(value.Visited) == "table"
    end
    local ok, err = saveJSON(path, data)
    if ok~=true then
        PlazaRouter.historyError(err or "HISTORY SAVE FAILED","write")
        return false
    end
    PlazaRouter.historyError(nil,"write")
    PlazaRouter.historyCache=PlazaRouter.copyHistory(data)
    return true
end


local function cleanPlazaDatabase(data)
    local now = os.time()
    for jobId, info in pairs(data.Active) do
        local timestamp = num(type(info) == "table" and info.Time or info)
        if not timestamp or timestamp < 0 or timestamp > now + 60
            or now - timestamp > PLAZA_HOP_SETTINGS.ActiveServerTimeout then data.Active[jobId] = nil end
    end
    for jobId, value in pairs(data.Visited) do
        local timestamp = num(value)
        if not timestamp or timestamp < 0 or timestamp > now + 60
            or now - timestamp > PLAZA_HOP_SETTINGS.RecentServerMemory then data.Visited[jobId] = nil end
    end
end

local function markCurrentPlazaServerStep()
    if PlazaRouter.touchDeviceClient(PlazaRouter.preparedTarget)~=true then return false end

    if
        not PlazaRouter.currentIsPlaza
        or not game.JobId
        or game.JobId == ""
    then

        return false
    end

    local data, loadStatus = loadPlazaDatabase()
    if not data or loadStatus == "ERROR" then return false end

    cleanPlazaDatabase(
        data
    )

    data.Active[
        game.JobId
    ] = {

        Owner =
            PLAZA_CLONE_ID,

        UserId =
            LocalPlayer.UserId,

        PlaceId =
            game.PlaceId,

        Time =
            os.time(),
    }

    data.Visited[
        game.JobId
    ] =
        os.time()

    return savePlazaDatabase(data)==true
end


local function markCurrentPlazaServer()
    local called,result=Runtime.runStorageBounded(markCurrentPlazaServerStep)
    local verified=called==true and result==true
    if verified then PlazaRouter.lastHeartbeatVerifiedAt=os.clock() end
    return verified
end

local function clearCurrentPlazaActive()

    if
        not game.JobId
        or game.JobId == ""
    then

        return
    end

    local data, loadStatus = loadPlazaDatabase()
    if not data or loadStatus == "ERROR" then return false end

    cleanPlazaDatabase(
        data
    )

    local info =
        data.Active[
            game.JobId
        ]

    if
        type(info)
            ~= "table"
        or info.Owner
            == PLAZA_CLONE_ID
        or info.UserId
            == LocalPlayer.UserId
    then

        data.Active[
            game.JobId
        ] =
            nil
    end

    savePlazaDatabase(
        data
    )
end


local function plazaNameScore(name)

    local lower =
        tostring(
            name
            or ""
        ):
        lower()

    if
        lower:find(
            "trading plaza",
            1,
            true
        )
    then

        return 100
    end

    if
        lower:find(
            "trade plaza",
            1,
            true
        )
    then

        return 95
    end

    if
        lower:find(
            "trading hub",
            1,
            true
        )
    then

        return 90
    end

    if
        lower:find(
            "trade hub",
            1,
            true
        )
    then

        return 85
    end

    if
        lower:find(
            "plaza",
            1,
            true
        )
        and (
            lower:find(
                "trad",
                1,
                true
            )
            ~= nil
        )
    then

        return 80
    end

    -- Last-resort fallback for a universe whose place is simply called
    -- "Trading". Lower priority than explicit Plaza / Hub names.
    if
        lower:find(
            "trading",
            1,
            true
        )
    then

        return 50
    end

    return 0
end


function PlazaRouter.operationCurrent(generation)
    return Runtime.alive() and not Runtime.permissionFailure and Gui.Parent ~= nil and Runtime.configurationReady() and Settings.autoTrade and Settings.plazaAutoRoute
        and (generation == nil or generation == (PlazaRouter.operationGeneration or 0))
end

local function decodeHTTPJSON(url, budgetDeadline)
    local generation=PlazaRouter.operationGeneration or 0
    local deadline=math.min(PlazaRouter.operationDeadline or (os.clock()+8.2),budgetDeadline or (os.clock()+8.2))
    local function current() return os.clock()<deadline and PlazaRouter.operationCurrent(generation) end
    local timeout=math.min(8,deadline-os.clock()-.2)
    if timeout<=.05 or not current() then return nil end
    local function decode(body)
        if type(body)~="string" or not body:find("%S") then return nil end
        local ok,value=pcall(HttpService.JSONDecode,HttpService,body)
        if ok and type(value)=="table" then return value end
    end
    local primary
    if type(REQUEST)=="function" then
        primary=function()
            local response=REQUEST({Url=url,URL=url,Method="GET",
                Headers={Accept="application/json",["Cache-Control"]="no-cache",["User-Agent"]="Mozilla/5.0"}})
            if not current() then return nil,0 end
            local body,status
            if type(response)=="string" then body,status=response,200
            elseif type(response)=="table" then
                body=response.Body or response.body
                status=tonumber(response.StatusCode or response.Status or response.status_code) or 0
            end
            if status==429 then return nil,429 end
            if status and status>=200 and status<400 then return decode(body),status end
            return nil,0
        end
    end
    local result=Runtime.httpTransportPair(primary,function()
        if not current() then return nil,0 end
        return decode(game:HttpGet(url,true)),200
    end,timeout,current)
    if current() and type(result)=="table" then return result end
end

local function getUniversePlacesForPlaza()
    local universeId = tonumber(game.GameId)
    if not universeId or universeId <= 0 then return {} end
    local generation = PlazaRouter.operationGeneration or 0
    local deadline = math.min(PlazaRouter.operationDeadline or (os.clock() + 10), os.clock() + 10)
    local urls = {
        "https://develop.roblox.com/v1/universes/" .. tostring(universeId) .. "/places?limit=100&sortOrder=Asc",
        "https://apis.roblox.com/universes/v1/universes/" .. tostring(universeId) .. "/places?limit=100&sortOrder=Asc",
    }
    local function current()
        return Runtime.alive() and os.clock() < deadline
            and generation == (PlazaRouter.operationGeneration or 0)
            and PlazaRouter.operationCurrent(generation)
    end
    for _, base in ipairs(urls) do
        local places, seen, cursors, cursor = {}, {}, {}, nil
        for _ = 1, 10 do
            if not current() then return {} end
            local url = base
            if cursor then
                local encoded = cursor:gsub("[^%w%-_%.~]", function(char) return string.format("%%%02X", char:byte()) end)
                url = base .. "&cursor=" .. encoded
            end
            local decoded = decodeHTTPJSON(url, deadline)
            if not current() then return {} end
            if type(decoded) ~= "table" or type(decoded.data) ~= "table" then break end
            for _, info in ipairs(decoded.data) do
                local id = type(info) == "table" and tonumber(info.id or info.Id)
                if id and id > 0 and not seen[id] then
                    seen[id] = true
                    places[#places + 1] = info
                end
            end
            cursor = decoded.nextPageCursor
            if cursor == nil or cursor == "" then break end
            if type(cursor) ~= "string" or #cursor > 2048 or cursors[cursor] then break end
            cursors[cursor] = true
        end
        if #places > 0 then return places end
    end
    return {}
end

local function getCurrentPlaceName()
    local generation = PlazaRouter.operationGeneration or 0
    local function current() return PlazaRouter.operationCurrent(generation) end
    local ok, info = Runtime.runBounded(function() return MarketplaceService:GetProductInfo(game.PlaceId) end, 5, current)
    if ok and current() and type(info) == "table" then return tostring(info.Name or "") end
    return ""
end

local function discoverTradingPlazaPlaces()

    local result =
        {}

    local seen =
        {}

    for _,
        info in ipairs(
            getUniversePlacesForPlaza()
        )
    do

        local id =
            tonumber(
                info.id
                or info.Id
            )

        local name =
            tostring(
                info.name
                or info.Name
                or ""
            )

        local score =
            plazaNameScore(
                name
            )

        if
            id
            and score > 0
            and not seen[id]
        then

            seen[id] =
                true

            result[
                #result + 1
            ] = {

                Id =
                    id,

                Name =
                    name,

                Score =
                    score,
            }
        end
    end

    -- Use the known Hub after suitable places returned by discovery.
    if not seen[KNOWN_TRADING_HUB_PLACE_ID] then
        seen[KNOWN_TRADING_HUB_PLACE_ID] = true
        result[#result + 1] = {
            Id = KNOWN_TRADING_HUB_PLACE_ID,
            Name = "Trading Hub",
            Score = 1,
        }
    end

    table.sort(
        result,

        function(a, b)

            if a.Score == b.Score then

                return
                    a.Id
                    < b.Id
            end

            return
                a.Score
                > b.Score
        end
    )

    return result
end


local function shufflePlazaList(list)

    for index =
        #list,
        2,
        -1
    do

        local other =
            math.random(
                1,
                index
            )

        list[index],
        list[other] =
            list[other],
            list[index]
    end
end


local function getPlazaServers(placeId,onPage)
    PlazaRouter.serverScans=PlazaRouter.serverScans or {}
    local key=tostring(placeId)
    local previous=PlazaRouter.serverScans[key]
    local cursor=previous and os.clock()<previous.expires and previous.cursor or nil
    local servers,visited={},{}
    local generation=PlazaRouter.operationGeneration or 0
    for _=1,PLAZA_HOP_SETTINGS.MaxPages do
        if not PlazaRouter.operationCurrent(generation)
            or (PlazaRouter.operationDeadline and os.clock()>=PlazaRouter.operationDeadline-.25) then break end
        local marker=cursor or "FIRST"
        if visited[marker] then PlazaRouter.serverScans[key]=nil break end
        visited[marker]=true
        local url="https://games.roblox.com/v1/games/" .. key .. "/servers/Public?sortOrder=Desc&excludeFullGames=true&limit=100"
        if cursor and cursor~="" then url ..= "&cursor=" .. HttpService:UrlEncode(cursor) end
        local decoded=decodeHTTPJSON(url)
        if type(decoded)~="table" or not PlazaRouter.operationCurrent(generation) then break end
        local page={}
        for _,server in ipairs(type(decoded.data)=="table" and decoded.data or {}) do
            if type(server)=="table" and server.id then servers[#servers+1],page[#page+1]=server,server end
        end
        local nextCursor=type(decoded.nextPageCursor)=="string" and decoded.nextPageCursor~="" and decoded.nextPageCursor or nil
        -- Advance before returning a selected target: failed reservations or
        -- teleports must not keep scanning the same already examined pages.
        if nextCursor and nextCursor~=cursor and not visited[nextCursor] then
            PlazaRouter.serverScans[key]={cursor=nextCursor,expires=os.clock()+300}
        else PlazaRouter.serverScans[key]=nil end
        if onPage then
            local target=onPage(page)
            if target then return servers,target end
        end
        if not nextCursor or nextCursor==cursor or visited[nextCursor] then break end
        cursor=nextCursor
        Runtime.task.wait()
    end
    return servers
end

local function plazaServerAllowed(
    serverId,
    database
)

    if
        not serverId
        or serverId == ""
        or serverId == game.JobId
    then

        return false
    end

    if
        database.Active[
            serverId
        ]
        or database.Visited[
            serverId
        ]
    then

        return false
    end

    return true
end


local function reservePlazaServer(
    placeId,
    serverId
)
    local generation = PlazaRouter.operationGeneration or 0
    if not PlazaRouter.operationCurrent(generation) or type(serverId) ~= "string" or serverId == "" or not PlazaRouter.ownsServer(serverId) then return false end

    local data, loadStatus = loadPlazaDatabase()
    if not data or loadStatus == "ERROR" then return false end

    cleanPlazaDatabase(
        data
    )

    if
        data.Active[
            serverId
        ]
        or data.Visited[
            serverId
        ]
    then

        return false
    end

    data.Active[
        serverId
    ] = {

        Owner =
            PLAZA_CLONE_ID,

        UserId =
            LocalPlayer.UserId,

        PlaceId =
            placeId,

        Time =
            os.time(),
    }

    data.Visited[
        serverId
    ] =
        os.time()

    PlazaRouter.reservations = PlazaRouter.reservations or {}
    local target = {PlaceId=placeId, JobId=serverId,operationGeneration=generation,
        reservation=tostring(PlazaRouter.operationGeneration or 0) .. ":" .. tostring(os.clock())}
    data.Active[serverId].Reservation = target.reservation
    -- Register ownership inside the worker before saving or returning its result.
    PlazaRouter.reservations[serverId] = target
    local completed,saved=pcall(function()
        if savePlazaDatabase(data)~=true then return false end
        if PlazaRouter.touchDeviceClient(target)~=true then return false end
        Runtime.task.wait(.2)
        return PlazaRouter.deviceReservationValid(target)==true and PlazaRouter.operationCurrent(generation)==true
    end)
    if not completed or saved~=true then
        PlazaRouter.revokeReservation(target)
        if not completed then
            PlazaRouter.lastReservationError=tostring(saved)
            Runtime.recordPermissionError(saved)
        end
        if PlazaRouter.releaseBounded then pcall(PlazaRouter.releaseBounded,target) end
        return false
    end
    return true
end


local function findNewPlazaServer(placeId)
    PlazaRouter.touchDeviceClient()

    local generation = PlazaRouter.operationGeneration or 0

    local database, loadStatus = loadPlazaDatabase()
    if not database or loadStatus == "ERROR" then return nil end

    cleanPlazaDatabase(
        database
    )

    local function choose(servers)
    if not PlazaRouter.operationCurrent(generation) then return nil end

    shufflePlazaList(
        servers
    )

    if #servers > 1 then

        local offset =
            (
                LocalPlayer.UserId
                % #servers
            )
            + 1

        local rotated =
            {}

        for index =
            0,
            #servers - 1
        do

            local sourceIndex =
                (
                    (
                        offset
                        + index
                        - 1
                    )
                    % #servers
                )
                + 1

            rotated[
                #rotated + 1
            ] =
                servers[
                    sourceIndex
                ]
        end

        servers =
            rotated
    end

    for _,
        server in ipairs(
            servers
        )
    do

        local serverId =
            tostring(
                server.id
                or ""
            )

        local playing =
            tonumber(
                server.playing
            )
            or 0

        local maxPlayers =
            tonumber(
                server.maxPlayers
            )
            or 0

        if
            maxPlayers > 0
            and playing >= 1
            and playing < maxPlayers
            and plazaServerAllowed(
                serverId,
                database
            )
            and reservePlazaServer(
                placeId,
                serverId
            )
        then

            local target=PlazaRouter.reservations and PlazaRouter.reservations[serverId]
            if target then target.Playing,target.MaxPlayers=playing,maxPlayers return target end
        end
    end

    return nil
    end
    local _, target = getPlazaServers(placeId, choose)
    return target
end


local function releasePlazaReservation(target)
    if not target or not target.JobId then return end
    local owned,releaseKey=PlazaRouter.revokeReservation(target)
    if not owned then return true end
    -- Publish the remaining intent first. A failed write is retried by the
    -- regular heartbeat, which now excludes this revoked reservation.
    local leaseOK=PlazaRouter.touchDeviceClient()==true
    local data, loadStatus = loadPlazaDatabase()
    if not data or loadStatus == "ERROR" then return false end
    local info = data.Active[target.JobId]
    if type(info) == "table" and info.Owner == PLAZA_CLONE_ID
        and (not owned.reservation or info.Reservation == owned.reservation) then
        data.Active[target.JobId], data.Visited[target.JobId] = nil, nil
        if not savePlazaDatabase(data) then return false end
    end
    if leaseOK and PlazaRouter.pendingReservationReleases[releaseKey]==owned then
        PlazaRouter.pendingReservationReleases[releaseKey]=nil
    end
    return leaseOK
end
PlazaRouter.releaseReservation = releasePlazaReservation

function PlazaRouter.flushReservationRelease()
    local _,target=next(PlazaRouter.pendingReservationReleases or {})
    if not target then return true end
    return releasePlazaReservation(target)
end



function PlazaRouter.rollbackOperation(generation)
    local targets,seen={},{}
    local pending=PlazaRouter.pendingTeleport and PlazaRouter.pendingTeleport.target
    local function revoke(target)
        if not target or target.operationGeneration~=generation then return end
        if pending and pending.JobId==target.JobId and pending.reservation==target.reservation then return end
        local key=target.JobId.."\0"..tostring(target.reservation or "")
        if seen[key] then return end
        seen[key]=true
        local owned=PlazaRouter.revokeReservation(target)
        if owned then targets[#targets+1]=owned end
    end
    for _,owned in pairs(table.clone(PlazaRouter.reservations or {})) do revoke(owned) end
    revoke(PlazaRouter.preparedTarget)
    return targets
end

function PlazaRouter.runOperation(fn)
    PlazaRouter.operationGeneration = (PlazaRouter.operationGeneration or 0) + 1
    local generation = PlazaRouter.operationGeneration
    local function current() return PlazaRouter.operationCurrent(generation) end
    PlazaRouter.operationDeadline = os.clock() + 30
    local ok, result = Runtime.runBounded(fn, 30, current)
    local interrupted=PlazaRouter.operationGeneration~=generation
    if not interrupted then PlazaRouter.operationGeneration,PlazaRouter.operationDeadline=generation+1,nil end
    if interrupted or not ok or result==false or result==nil then
        -- A protected inner call may have converted an exception to false/nil.
        -- Revoke every claim of this operation before any cleanup can yield.
        local targets=PlazaRouter.rollbackOperation(generation)
        if not interrupted and not PlazaRouter.pendingTeleport then
            PlazaRouter.preparing,PlazaRouter.readyForTrading,PlazaRouter.clearSince=false,true,nil
            PlazaRouter.retryAt=os.clock()+PLAZA_HOP_SETTINGS.RetrySeconds
        end
        for _,target in ipairs(targets) do pcall(PlazaRouter.releaseBounded,target) end
    end
    if interrupted then return false,"ROUTER CANCELLED" end
    return ok,result
end


local function teleportFailed(reason)
    local pending = PlazaRouter.pendingTeleport
    if not pending then return end
    PlazaRouter.pendingTeleport = nil
    PlazaRouter.teleporting, PlazaRouter.preparing = false, false
    PlazaRouter.readyForTrading = true
    PlazaRouter.clearSince = nil
    PlazaRouter.retryAt = os.clock() + PLAZA_HOP_SETTINGS.RetrySeconds
    PlazaRouter.releaseBounded(pending.target)
    markCurrentPlazaServer()
    plazaLog("TELEPORT FAILED • TRADING RESUMED • RETRY LATER", tostring(reason))
end

local function plazaTradeClear()
    local state = Runtime.state
    local pendingRequest = state and state.target and state.target.Parent
        and (state.requestSendingAt ~= nil or (state.requestStarted ~= nil
            and os.clock() < (state.requestUncertainUntil or (state.requestStarted + Settings.requestTimeout))))
    local live,status=getTrade()
    if status=="ERROR" or live or pendingRequest or Runtime.requestRiskActive() then
        PlazaRouter.clearSince = nil
        return false
    end
    PlazaRouter.clearSince = PlazaRouter.clearSince or os.clock()
    return os.clock() - PlazaRouter.clearSince >= 8
end

-- A local copy is queued once and reused on the destination server. No network
-- loader, guessed URL or external auto-execute setting is required.
function Runtime.prepareTeleportResumeStep(authorization)
    if not Runtime.alive() or not Settings.autoTrade then return false, "AUTO TRADE OFF" end
    local cloneSlot,cloneCount=num(PlazaRouter.cloneSlot),num(PlazaRouter.cloneCount)
    if not PlazaRouter.slotValid or not cloneSlot or not cloneCount or cloneSlot%1~=0 or cloneCount%1~=0
        or cloneCount<1 or cloneCount>64 or cloneSlot<1 or cloneSlot>cloneCount then return false,"INVALID CLONE ASSIGNMENT" end
    local assignment=PlazaRouter.explicitCloneSlots and tostring(cloneSlot).."/"..tostring(cloneCount) or "AUTO"
    if Runtime.resumeQueued and Runtime.resumeAssignment~=assignment then return false,"CLONE ASSIGNMENT CHANGED / RESTART REQUIRED" end
    local generation = Runtime.resumeGeneration or 0
    local function current() return Runtime.alive() and Settings.autoTrade and generation == (Runtime.resumeGeneration or 0)
        and (not authorization or authorization()) end
    if Runtime.pendingSettings() then
        local saved, why = Runtime.flushSettings()
        if not saved or Runtime.pendingSettings() then return false, "SETTINGS NOT YET SAVED: " .. tostring(why) end
    end
    if not current() or Runtime.settingsReadFailed or Runtime.fileReadBlocked[SETTINGS_FILE]
        or (ENV.__AM_ANALYZER_EXPLICIT_STOP and ENV.__AM_ANALYZER_EXPLICIT_STOP[tostring(LocalPlayer.UserId)]) then
        return false, "AUTO TRADE OFF / SETTINGS UNVERIFIED"
    end
    local source = ENV.__AM_ANALYZER_RESTART_SOURCE
    local queue = queue_on_teleport or queueonteleport
    if type(queue) ~= "function" and type(syn) == "table" then queue = syn.queue_on_teleport end
    if type(queue) ~= "function" and type(fluxus) == "table" then queue = fluxus.queue_on_teleport end
    if type(source) ~= "string" or source == "" or type(queue) ~= "function"
        or type(readfile) ~= "function" or type(writefile) ~= "function" or type(loadstring) ~= "function" then
        return false, "QUEUE / LOCAL FILE API UNAVAILABLE"
    end
    local id = tostring(LocalPlayer.UserId)
    local scriptFile, flagFile = "am_analyzer_resume_" .. id .. ".lua", "am_analyzer_resume_" .. id .. ".flag"
    local ok, err = pcall(function()
        writefile(scriptFile, source)
        if readfile(scriptFile) ~= source then error("RESUME SCRIPT NOT VERIFIED") end
        if not current() then error("RESUME CANCELLED") end
        writefile(flagFile, "RUN")
        if not current() then error("RESUME CANCELLED") end
        if readfile(flagFile) ~= "RUN" then error("RESUME FLAG NOT VERIFIED") end
    end)
    if not ok or not current() then
        Runtime.disarmTeleportResume()
        return false, tostring(err or "RESUME CANCELLED")
    end
    Runtime.resumeDisarmFailed = false
    if not Runtime.resumeCleanup then
        Runtime.resumeCleanup = true
        Runtime.cleanups[#Runtime.cleanups + 1] = function() pcall(writefile, flagFile, "STOP") end
    end
    if Runtime.resumeQueued then return true end
    local payload = string.format([=[
repeat task.wait() until game:IsLoaded()
local env = type(getgenv) == "function" and getgenv() or _G
local bootKey = tostring(game.JobId) .. ":" .. tostring(game.PlaceId)
if env.__AM_ANALYZER_TELEPORT_BOOT == bootKey then return end
if tostring(game:GetService("Players").LocalPlayer.UserId) ~= %q then return end
local ok, source = pcall(function()
    if readfile(%q) ~= "RUN" then return nil end
    return readfile(%q)
end)
if not ok or type(source) ~= "string" or source == "" then return end
local fn, err = loadstring(source)
if not fn then warn("AM AUTO-RESUME: " .. tostring(err)) return end
env.__AM_ANALYZER_TELEPORT_BOOT = bootKey
env.__AM_ANALYZER_RESTART_SOURCE = source
env.AMVGG_PLAZA_CLONE_SLOT,env.AMVGG_PLAZA_CLONE_COUNT = %s,%s
env.__AM_ANALYZER_DEVICE_CLIENT_ID = %q
local started, result, failure = pcall(fn)
local runtime = env.__AM_ANALYZER_RUNTIME
if (not started or result == false or (type(runtime)=="table" and runtime.bootStatus~=nil and runtime.bootStatus~="READY"))
    and env.__AM_ANALYZER_TELEPORT_BOOT == bootKey then
    env.__AM_ANALYZER_TELEPORT_BOOT = nil
    warn("AM AUTO-RESUME: " .. tostring(not started and result or failure or "BOOT FAILED"))
end
]=], id, flagFile, scriptFile,PlazaRouter.explicitCloneSlots and tostring(cloneSlot) or "nil",
        PlazaRouter.explicitCloneSlots and tostring(cloneCount) or "nil",PlazaRouter.deviceClientID)
    if not current() then return false,"RESUME CANCELLED" end
    ok, err = pcall(queue, payload)
    if not ok or not current() then return false,tostring(err or "RESUME CANCELLED") end
    Runtime.resumeQueued = true
    Runtime.resumeAssignment=assignment
    return true
end

function PlazaRouter.releaseBounded(target)
    if not target then return true end
    return Runtime.runBounded(function() return releasePlazaReservation(target) end,2,Runtime.alive)
end

function Runtime.prepareTeleportResume()
    if not Runtime.alive() or not Settings.autoTrade then return false,"AUTO TRADE OFF" end
    local generation=Runtime.resumeGeneration or 0
    local routeGeneration=PlazaRouter.operationGeneration or 0
    local previous=Runtime.resumePreparation
    if previous and not previous.finished and os.clock()<(previous.deadline or 0)
        and previous.generation==generation and previous.routeGeneration==routeGeneration then
        return false,"RESUME PREPARATION BUSY"
    end
    if previous then previous.cancelled=true end
    local operation={generation=generation,routeGeneration=routeGeneration,deadline=os.clock()+8}
    Runtime.resumePreparation=operation
    local function current()
        return not operation.cancelled and not operation.finished and Runtime.resumePreparation==operation
            and Runtime.alive() and Settings.autoTrade and generation==(Runtime.resumeGeneration or 0)
            and routeGeneration==(PlazaRouter.operationGeneration or 0) and os.clock()<operation.deadline
    end
    local ok,result,why=Runtime.runBounded(function() return Runtime.prepareTeleportResumeStep(current) end,8,current)
    local authorized=current()
    operation.finished=true
    if Runtime.resumePreparation==operation then Runtime.resumePreparation=nil end
    if ok and result==true and authorized then return true end
    operation.cancelled=true
    -- Release the trading gate before any best-effort storage cleanup.
    PlazaRouter.preparing,PlazaRouter.readyForTrading,PlazaRouter.clearSince=false,true,nil
    PlazaRouter.retryAt=os.clock()+60
    local disarmed=Runtime.atomicCheck(Runtime.disarmTeleportResume)
    if disarmed~=true then Runtime.resumeDisarmFailed=true end
    return false,tostring(ok and (why or "RESUME CANCELLED") or result or "RESUME PREPARATION TIMEOUT")
end


local function teleportToPlazaTarget(placeId, serverId)
    local target = (PlazaRouter.reservations or {})[serverId] or {PlaceId = placeId, JobId = serverId}
    -- This is the final guard after HTTP and reservation work. No yield is
    -- permitted between this check and initiating the teleport.
    if Runtime.permissionFailure or not Runtime.alive() or not Gui.Parent or not Runtime.configurationReady() or not Settings.autoTrade or not Settings.plazaAutoRoute
        or PlazaRouter.teleporting or not plazaTradeClear() then
        PlazaRouter.releaseBounded(target)
        return false
    end
    local resumeOK, resumeError = Runtime.prepareTeleportResume()
    if not resumeOK then
        PlazaRouter.preparing, PlazaRouter.readyForTrading = false, true
        PlazaRouter.retryAt = os.clock() + 60
        PlazaRouter.releaseBounded(target)
        plazaLog("TELEPORT BLOCKED • AUTO-RESUME UNAVAILABLE", resumeError)
        return false
    end
    if serverId and serverId~="" then
        local checked,reserved=Runtime.runStorageBounded(function() return PlazaRouter.deviceReservationValid(target) end)
        if not checked or not reserved then PlazaRouter.releaseBounded(target) return false end
    end
    -- File and queue APIs may yield, so repeat the final live guard afterward.
    if Runtime.permissionFailure or not Runtime.alive() or not Gui.Parent or not Runtime.configurationReady() or not Settings.autoTrade or not Settings.plazaAutoRoute
        or PlazaRouter.teleporting or not plazaTradeClear() then
        PlazaRouter.releaseBounded(target)
        return false
    end
    PlazaRouter.preparedTarget = nil
    PlazaRouter.teleporting, PlazaRouter.readyForTrading = true, false
    PlazaRouter.pendingTeleport = {target = target, started = os.clock()}
    local ok, err = pcall(function()
        if serverId and serverId ~= "" then
            TeleportService:TeleportToPlaceInstance(placeId, serverId, LocalPlayer)
        else
            TeleportService:Teleport(placeId, LocalPlayer)
        end
    end)
    if not ok then Runtime.recordPermissionError(err) teleportFailed(err) return false end
    return PlazaRouter.pendingTeleport ~= nil
end


local function routeNormalServerToPlaza()

    local generation = PlazaRouter.operationGeneration or 0

    local currentPlaceId =
        tonumber(
            game.PlaceId
        )

    -- Fast path: recognize the current Hub without any HTTP dependency.
    if currentPlaceId == KNOWN_TRADING_HUB_PLACE_ID then

        PlazaRouter.currentIsPlaza =
            true

        PlazaRouter.currentPlazaPlaceId =
            currentPlaceId

        PlazaRouter.readyForTrading =
            true

        markCurrentPlazaServer()

        plazaLog(
            "TRADING HUB DETECTED • DIRECT PLACE ID",
            currentPlaceId,
            "HOP IN",
            valueText(Settings.plazaHopMinutes),
            "MIN"
        )

        return true
    end

    local plazaPlaces =
        discoverTradingPlazaPlaces()

    if not PlazaRouter.operationCurrent(generation) then return false end

    PlazaRouter.plazaPlaces =
        plazaPlaces

    PlazaRouter.lastClassification =
        os.clock()

    for _,
        place in ipairs(
            plazaPlaces
        )
    do

        if
            tonumber(
                place.Id
            )
            == currentPlaceId
        then

            PlazaRouter.currentIsPlaza =
                true

            PlazaRouter.currentPlazaPlaceId =
                currentPlaceId

            PlazaRouter.readyForTrading =
                true

            markCurrentPlazaServer()

            plazaLog(
                "TRADING PLAZA DETECTED",
                place.Name,
                "PLACE=",
                currentPlaceId,
                "HOP IN",
                valueText(
                    Settings.plazaHopMinutes
                ),
                "MIN"
            )

            return true
        end
    end

    -- If the universe-place endpoint is temporarily unavailable, at least
    -- detect that the CURRENT place itself is clearly a Trading Plaza.
    do

        local currentName =
            getCurrentPlaceName()

        if not PlazaRouter.operationCurrent(generation) then return false end

        if
            plazaNameScore(
                currentName
            )
            > 0
        then

            PlazaRouter.currentIsPlaza =
                true

            PlazaRouter.currentPlazaPlaceId =
                currentPlaceId

            PlazaRouter.readyForTrading =
                true

            markCurrentPlazaServer()

            plazaLog(
                "TRADING PLAZA DETECTED BY CURRENT NAME",
                currentName,
                "PLACE=",
                currentPlaceId
            )

            return true
        end
    end

    PlazaRouter.currentIsPlaza =
        false

    PlazaRouter.currentPlazaPlaceId =
        nil

    PlazaRouter.readyForTrading =
        false

    if #plazaPlaces == 0 then

        plazaLog(
            "PLAZA PLACE NOT FOUND • RETRY IN",
            PLAZA_HOP_SETTINGS.RetrySeconds,
            "SEC"
        )

        return false
    end

    for _, targetPlace in ipairs(plazaPlaces) do
        if not PlazaRouter.operationCurrent(generation) then return false end
        plazaLog("NORMAL SERVER -> TRADING PLAZA", targetPlace.Name, "PLACE=", targetPlace.Id)
        setTestStatus("NORMAL SERVER • FINDING TRADING PLAZA", C.YELLOW)
        local historyFailures = PlazaRouter.historyFailureEpoch or 0
        local ok, targetServer = pcall(findNewPlazaServer, targetPlace.Id)
        if not PlazaRouter.operationCurrent(generation) then return false end
        if ok and targetServer then
            plazaLog("ROUTE SERVER", targetServer.JobId, targetServer.Playing .. "/" .. targetServer.MaxPlayers)
            return teleportToPlazaTarget(targetServer.PlaceId, targetServer.JobId)
        end
        if not ok then plazaLog("PLAZA CANDIDATE FAILED", targetPlace.Id, tostring(targetServer)) end
        if (PlazaRouter.historyFailureEpoch or 0) ~= historyFailures then break end
    end

    -- A random destination would bypass the per-clone partition.
    plazaLog("NO RESERVED PLAZA SERVER • TRADING RESUMED • RETRY LATER",
        PlazaRouter.storageError or "slot " .. PlazaRouter.cloneSlot .. "/" .. PlazaRouter.cloneCount)
    return false
end


local function hopCurrentTradingPlaza()
    if not PlazaRouter.currentIsPlaza or not Runtime.alive() or not Gui.Parent
        or not Settings.autoTrade or not Settings.plazaAutoRoute or PlazaRouter.teleporting then return false end
    PlazaRouter.preparing = true
    if not plazaTradeClear() then return false end
    local placeId = tonumber(PlazaRouter.currentPlazaPlaceId) or tonumber(game.PlaceId)
    if not placeId then PlazaRouter.preparing = false return false end
    local ok, target = PlazaRouter.runOperation(function() return findNewPlazaServer(placeId) end)
    if not ok or not target then
        PlazaRouter.preparing = false
        PlazaRouter.retryAt = os.clock() + PLAZA_HOP_SETTINGS.RetrySeconds
        plazaLog("NEW PLAZA SERVER NOT FOUND • RETRY LATER", ok and "" or tostring(target))
        return false
    end
    PlazaRouter.preparedTarget = target
    local hopped = teleportToPlazaTarget(target.PlaceId, target.JobId)
    if not hopped then PlazaRouter.releaseBounded(target) PlazaRouter.preparedTarget = nil end
    PlazaRouter.preparing = false
    return hopped
end


function Runtime.cancelPlazaRouting()
    PlazaRouter.operationGeneration = (PlazaRouter.operationGeneration or 0) + 1
    PlazaRouter.preparing, PlazaRouter.clearSince = false, nil
    if not PlazaRouter.pendingTeleport then
        PlazaRouter.teleporting, PlazaRouter.readyForTrading = false, true
        local targets=table.clone(PlazaRouter.reservations or {})
        local prepared=PlazaRouter.preparedTarget
        PlazaRouter.preparedTarget=nil
        Runtime.task.spawn(function()
            for _,target in pairs(targets) do PlazaRouter.releaseBounded(target) end
            PlazaRouter.releaseBounded(prepared)
        end)
    end
end

plazaLog(
    "ROUTER BOOT",
    "ENABLED=",
    Settings.plazaAutoRoute
    and "YES"
    or "NO",
    "PLACE=",
    game.PlaceId,
    "HOP=",
    Settings.plazaHopMinutes,
    "MIN"
)


-- One persistent supervisor owns routing, hopping and failure recovery.
Runtime.connect(TeleportService.TeleportInitFailed, function(player, _, message, placeId, options)
    local pending = PlazaRouter.pendingTeleport
    if player ~= LocalPlayer or not pending or tonumber(placeId) ~= tonumber(pending.target.PlaceId) then return end
    if options and pending.target.JobId then
        local ok, job = pcall(function() return options.ServerInstanceId end)
        if ok and job and job ~= "" and job ~= pending.target.JobId then return end
    end
    teleportFailed(message)
end)
Runtime.cleanups[#Runtime.cleanups + 1] = function()
    for _, target in pairs(table.clone(PlazaRouter.reservations or {})) do releasePlazaReservation(target) end
    releasePlazaReservation(PlazaRouter.preparedTarget)
    if PlazaRouter.pendingTeleport then releasePlazaReservation(PlazaRouter.pendingTeleport.target) end
    clearCurrentPlazaActive()
end

Runtime.task.spawn(function()
    local lastHeartbeat = -math.huge
    local enteredAt = os.clock()
    if tonumber(game.PlaceId) == KNOWN_TRADING_HUB_PLACE_ID then
        PlazaRouter.currentIsPlaza, PlazaRouter.currentPlazaPlaceId = true, tonumber(game.PlaceId)
        PlazaRouter.readyForTrading = true
    end
    while Runtime.alive() and Gui.Parent do
        local now = os.clock()
        if now>=(PlazaRouter.deviceHeartbeatAt or 0) then
            local registrationOK,registered=Runtime.runStorageBounded(function() return PlazaRouter.touchDeviceClient(PlazaRouter.preparedTarget) end)
            PlazaRouter.deviceHeartbeatAt=os.clock()+PLAZA_HOP_SETTINGS.HeartbeatSeconds
            if registrationOK~=true or registered~=true then PlazaRouter.historyError("CLIENT LEASE STORAGE UNAVAILABLE","write") end
            if registrationOK==true and registered==true and next(PlazaRouter.pendingReservationReleases or {}) then
                local cleanupOK,cleaned=Runtime.runStorageBounded(PlazaRouter.flushReservationRelease)
                if cleanupOK~=true or cleaned~=true then PlazaRouter.historyError("RESERVATION CLEANUP PENDING","write") end
            end
        end
        if PlazaRouter.pendingTeleport then
            if now - PlazaRouter.pendingTeleport.started >= 45 then
                teleportFailed("No completed departure within 45 seconds")
            end
        elseif Runtime.permissionFailure then
            PlazaRouter.preparing,PlazaRouter.clearSince=false,nil
        elseif not Runtime.configurationReady() then
            PlazaRouter.preparing,PlazaRouter.clearSince=false,nil
        elseif not Settings.autoTrade or not Settings.plazaAutoRoute then
            PlazaRouter.preparing, PlazaRouter.readyForTrading, PlazaRouter.clearSince = false, true, nil
        elseif now >= (PlazaRouter.retryAt or 0) then
            if PlazaRouter.currentIsPlaza then
                if now - lastHeartbeat >= PLAZA_HOP_SETTINGS.HeartbeatSeconds then
                    local heartbeatOK,heartbeatResult=Runtime.runStorageBounded(markCurrentPlazaServer)
                    if not heartbeatOK or heartbeatResult==false then PlazaRouter.historyError("HEARTBEAT STORAGE UNAVAILABLE","write") end
                    lastHeartbeat = now
                end
                local minutes = math.max(0, tonumber(Settings.plazaHopMinutes) or 15)
                if minutes > 0 and now - enteredAt >= minutes * 60 then
                    hopCurrentTradingPlaza()
                else
                    PlazaRouter.preparing = false
                    PlazaRouter.clearSince = nil
                end
            else
                -- Stop new outbound requests while preparing. Incoming or
                -- existing trades are still managed by the main controller.
                PlazaRouter.preparing = true
                if plazaTradeClear() then
                    local ok, result = PlazaRouter.runOperation(routeNormalServerToPlaza)
                    if not PlazaRouter.teleporting then
                        PlazaRouter.preparing = false
                        PlazaRouter.readyForTrading = true
                        if ok and result and PlazaRouter.currentIsPlaza then
                            enteredAt, lastHeartbeat = os.clock(), -math.huge
                        else
                            PlazaRouter.retryAt = os.clock() + PLAZA_HOP_SETTINGS.RetrySeconds
                            if not ok then plazaLog("ROUTER ERROR", tostring(result)) end
                        end
                    end
                end
            end
        end
        Runtime.task.wait(1)
    end
end)

end -- PLAZA ROUTER LOCAL SCOPE (prevents Luau main-chunk local limit)

local function scanInventoryAndLog(reason)

    local raw =
        inventoryItems()

    local list =
        valuedInventory()

    local prefix =
        tostring(
            reason
            or "MANUAL SCAN"
        )

    testLog(
        prefix,
        "ALL UNLOCKED =",
        #raw,
        "SAFE =",
        #list
    )

    for i = 1,
        math.min(
            #list,
            15
        )
    do

        local item =
            list[i]

        testLog(
            "#"
            .. i,
            item.isPet
            and "[PET]"
            or "[ITEM]",
            item.name,
            item.variant,
            "=",
            valueText(
                item.value
            ),
            item.estimated
            and "(EST)"
            or ""
        )
    end

    if list[1] then

        testLog(
            "BEST / SHOWCASE =",
            list[1].name,
            list[1].variant,
            valueText(
                list[1].value
            )
        )
    else

        testLog(
            "BEST / SHOWCASE = NONE"
        )
    end

    return list
end


Runtime.connect(ScanInventory.Activated,
    function()

        Runtime.task.spawn(
            function()

                scanInventoryAndLog(
                    "MANUAL SCAN"
                )
            end
        )
    end
)


--============================================================
-- AUTO STATE
--============================================================

local InventoryFlow

local State = {

    target =
        nil,

    requestStarted =
        nil,

    tradeID =
        nil,

    tradeStarted =
        nil,

    partner =
        nil,

    lastSignature =
        nil,

    lastOurSignature =
        nil,

    lastTheirSignature =
        nil,

    theirRevision =
        0,

    changedAt =
        nil,

    theirChangedAt =
        nil,

    acceptedSignature =
        nil,

    firstAcceptAt =
        nil,

    firstAcceptSignature =
        nil,

    confirmWaitLoggedSignature =
        nil,

    acceptReadySignature =
        nil,

    acceptReadySince =
        nil,

    evaluationLoggedSignature =
        nil,

    optimizedSignature =
        nil,

    askStarted =
        nil,

    askSignature =
        nil,

    unknownStarted =
        nil,

    unknownSignature =
        nil,

    initialAsk =
        false,

    showcaseAddedAt =
        nil,

    declineSent =
        false,

    showcaseTried =
        {},
}


Runtime.state = State

local PlayerCooldowns =
    {}


local function resetState()
    State.requestSendingAt, State.requestUncertainUntil = nil, nil
    State.chatAskAttempts, State.askSent = nil, nil
    State.firstAcceptObserved, State.firstAcceptSentAt, State.emptyTheirSince = nil, nil, nil
    State.confirmationKey, State.confirmationAt = nil, nil
    InventoryFlow.stop("trade state reset")
    State.unacceptRequired, State.declineRequested, State.policySignature = nil, nil, nil
    State.optimizedOurSignature, State.confirmPending, State.showcasePending, State.showcaseAttemptAt, State.waitForFirstAt = nil, nil, nil, nil, nil

    State.target =
        nil

    State.requestStarted =
        nil

    State.tradeID =
        nil

    State.tradeStarted =
        nil

    State.partner =
        nil

    State.lastSignature =
        nil

    State.lastOurSignature =
        nil

    State.lastTheirSignature =
        nil

    State.theirRevision =
        0

    State.changedAt =
        nil

    State.theirChangedAt =
        nil

    State.acceptedSignature =
        nil

    State.firstAcceptAt =
        nil

    State.firstAcceptSignature =
        nil

    State.confirmWaitLoggedSignature =
        nil

    State.acceptReadySignature =
        nil

    State.acceptReadySince =
        nil

    State.evaluationLoggedSignature =
        nil

    State.optimizedSignature =
        nil

    State.askStarted =
        nil

    State.askSignature =
        nil

    State.unknownStarted =
        nil

    State.unknownSignature =
        nil

    State.initialAsk =
        false

    State.showcaseAddedAt =
        nil

    State.declineSent =
        false

    State.showcaseFinished = nil
    State.showcaseAttempts, State.showcaseStockSignature = nil, nil
    State.showcaseTried =
        {}
end


local function cooldown(player)
    local id = Runtime.playerID(player)

    if not id then
        local name = playerName(player):lower()
        for _, candidate in ipairs(Players:GetPlayers()) do
            if candidate.Name:lower() == name then id = candidate.UserId break end
        end
    end
    if id then PlayerCooldowns[id] = os.clock() + Settings.playerCooldown end
end


local function randomPlayer()

    local list =
        {}

    local now =
        os.clock()

    for id,expires in pairs(PlayerCooldowns) do
        if now>=expires then PlayerCooldowns[id]=nil end
    end
    for _,
        player in ipairs(
            Players:GetPlayers()
        )
    do

        if
            player ~= LocalPlayer
            and now
                >= (
                    PlayerCooldowns[
                        player.UserId
                    ]
                    or 0
                )
        then

            list[
                #list + 1
            ] =
                player
        end
    end

    if #list == 0 then
        return nil
    end

    return
        list[
            math.random(
                1,
                #list
            )
        ]
end


--============================================================
-- SEND TRADE
--============================================================

local function sendTrade(player)
    if Runtime.requestRiskActive() then return false, "REQUEST RESULT PENDING" end
    local generation = AutoTradeGeneration
    local id = player and player.UserId
    local function allowed()
        return Runtime.alive() and Settings.autoTrade and generation == AutoTradeGeneration
            and not PlazaRouter.preparing and not PlazaRouter.teleporting and player and player.UserId == id
            and select(2, getTrade()) == "ABSENT"
    end
    if not allowed() or not TradeRemote.SendRequest or getTrade() then return false end
    for _, argument in ipairs({player, player.Name, player.UserId}) do
        if Runtime.requestRiskActive() then return false,"REQUEST RESULT PENDING" end
        if not allowed() or getTrade() then return false end
        local attempt = {}
        local wait=math.max(1,num(Settings.requestTimeout) or 30)
        local risk={account=LocalPlayer.UserId,target=id,duration=math.max(30,wait),wait=wait}
        local ok, result = Runtime.invokeRemote(TradeRemote.SendRequest, {idle=allowed, attemptRecord=attempt,requestRisk=risk}, argument)
        if not ok and not Runtime.requestRiskActive() and result == "REMOTE BUSY" then
            ENV.__AM_ANALYZER_REQUEST_RISK = {account=LocalPlayer.UserId,
                expires=os.clock()+math.max(30, num(Settings.requestTimeout) or 30), target=id}
        end
        if not allowed() then return false, Runtime.requestRiskActive() and "REQUEST RESULT PENDING" or result end
        if ok and result ~= false then return true, "SENT" end
        if not ok then
            if result == "REMOTE TIMEOUT" or result == "REMOTE CANCELLED" or result == "REMOTE BUSY"
                or result == "REMOTE MISSING" or result == "REMOTE ENDPOINT UNAVAILABLE" then return false,result end
            return false,"REMOTE UNCERTAIN: " .. tostring(result)
        end
    end
    return false
end



-- ACCEPT FLAGS
--============================================================

local function accepted(offer)
    return Runtime.offerAccepted(offer)
end


local function confirmed(offer)

    return

        type(offer) == "table"

        and (
            offer.confirmed
                == true

            or offer.is_confirmed
                == true
        )
end


function Runtime.clearAcceptState()
    State.confirmationKey, State.confirmationAt = nil, nil
    State.acceptedSignature, State.firstAcceptAt, State.firstAcceptSignature = nil, nil, nil
    State.confirmWaitLoggedSignature, State.confirmPending = nil, nil
    State.firstAcceptObserved, State.firstAcceptSentAt = nil, nil
end

function Runtime.observeFirstAccept(trade, mine)
    if Runtime.tradeInConfirmation(trade) then
        local key = Runtime.tradeKey(trade, select(4, getTradeSides(trade)))
        if State.confirmationKey ~= key or not State.confirmationAt then
            State.confirmationKey, State.confirmationAt = key, os.clock()
            State.confirmPending = nil
        end
    else
        State.confirmationKey, State.confirmationAt, State.confirmPending = nil, nil, nil
    end
    local signature = fullSignature(mine, select(2, getTradeSides(trade)))
    if accepted(mine) or Runtime.tradeInConfirmation(trade) then
        if State.firstAcceptSignature and State.firstAcceptSignature ~= signature
            and (State.firstAcceptObserved or State.firstAcceptSentAt) then return end
        if not State.firstAcceptObserved or State.firstAcceptSignature ~= signature then
            State.acceptedSignature, State.firstAcceptSignature = signature, signature
            State.firstAcceptAt, State.confirmWaitLoggedSignature = os.clock(), nil
        end
        State.firstAcceptObserved = true
        if Runtime.acceptPending then Runtime.acceptPending.observed=true end
    elseif State.firstAcceptObserved then
        Runtime.acceptPending=nil
        -- This is an observed true -> false transition, not a pending RPC.
        Runtime.clearAcceptState()
        State.acceptReadySignature, State.acceptReadySince = nil, nil
        State.changedAt = os.clock()
    end
end


function Runtime.acceptanceInFlight(trade)
    local mine, _, _, partner = getTradeSides(trade)
    local key = Runtime.tradeKey(trade, partner)
    if not mine or not key then return false end
    local request = Runtime.acceptPending
    if request and request.key == key and request.started and not request.observed then return true end
    local pending = State.unacceptRequired
    if pending and pending.key == key then return true end
    return ENV.__AM_ANALYZER_CANCELLATION and ENV.__AM_ANALYZER_CANCELLATION.key == key or false
end

local function unaccept(myOffer,expectedContext)
    if type(expectedContext)~="table" or not expectedContext.key then return false end
    local live=Runtime.liveContext(expectedContext,false,false)
    if not live then return false end
    local mine, _, _, partner = getTradeSides(live)
    if not mine or (State.tradeID and tostring(live.trade_id or live.id or playerName(partner)) ~= State.tradeID) then return false end
    if offerSignature(mine) ~= offerSignature(myOffer) then return false end
    local key = Runtime.tradeKey(live, partner)
    local request = Runtime.acceptPending
    if request and request.key == key and request.started and not request.observed then
        State.unacceptRequired = State.unacceptRequired or {key=key,since=os.clock()}
        Runtime.beginAcceptanceCancellation("Accept not yet observed", expectedContext)
        return false
    end
    if not accepted(mine) and not Runtime.tradeInConfirmation(live) then
        State.unacceptRequired = nil
        Runtime.clearAcceptState()
        return true
    end
    -- Keep this barrier until a live negotiation offer is visibly unaccepted.
    -- Neither an exception nor an RPC acknowledgement proves that transition.
    if not State.unacceptRequired or State.unacceptRequired.key ~= key then
        State.unacceptRequired = {key = key, since = os.clock()}
    end
    local pending = State.unacceptRequired
    if pending.busy or (pending.lastAttempt and os.clock() - pending.lastAttempt < 2) then return false end
    if not TradeRemote.Unaccept then return false end
    pending.lastAttempt, pending.busy = os.clock(), true
    local ok, result = Runtime.invokeRemote(TradeRemote.Unaccept,{context=expectedContext,mine=false,prices=false})
    pending.busy = false
    local current = getTrade()
    local currentMine, _, _, currentPartner = getTradeSides(current)
    if State.unacceptRequired ~= pending or not currentMine or Runtime.tradeKey(current, currentPartner) ~= key then return false end
    if not accepted(currentMine) and not Runtime.tradeInConfirmation(current) then
        State.unacceptRequired = nil
        Runtime.clearAcceptState()
        testLog("UNACCEPT OBSERVED")
        return true
    end
    testLog(ok and result ~= false and "UNACCEPT SENT • WAIT LIVE RESET" or "UNACCEPT FAILED • RETRY")
    return false
end

local function decline(expectedContext)
    if not Settings.autoTrade then return false end
    local context = expectedContext or Runtime.captureTrade(getTrade())
    local live = Runtime.liveContext(context, false, false)
    if not live then return false end
    local mine, _, _, partner = getTradeSides(live)
    if not mine or (State.tradeID and tostring(live.trade_id or live.id or playerName(partner)) ~= State.tradeID) then return false end
    local key = Runtime.tradeKey(live, partner)
    if not State.declineRequested or State.declineRequested.key ~= key then State.declineRequested = {key = key} end
    local pending = State.declineRequested
    if InventoryFlow then InventoryFlow.stop("Trade cancellation requested") end
    if pending.busy or (pending.lastAttempt and os.clock() - pending.lastAttempt < 2) then return false end
    if not TradeRemote.Decline then return false end
    pending.lastAttempt, pending.busy = os.clock(), true
    local ok, result = Runtime.invokeRemote(TradeRemote.Decline, {context=context, mine=false, prices=false})
    pending.busy = false
    local current = Runtime.liveContext(context, false, false)
    local currentMine, _, _, currentPartner = getTradeSides(current)
    if not current or State.declineRequested ~= pending then return false end
    if not currentMine or Runtime.tradeKey(current, currentPartner) ~= key then return ok and result ~= false end
    State.declineSent = ok and result ~= false
    testLog(State.declineSent and "DECLINE SENT • WAIT TRADE CLOSED" or "DECLINE FAILED • RETRY")
    return State.declineSent
end

-- Read without recursively invoking cancellation/error handlers. A suspended
-- provider is an unreadable state, never evidence that the trade has closed.
function Runtime.readCancellationTrade()
    local trade,status=Runtime.atomicCheck(function()
        local failed=false
        for _,key in ipairs({"trade","trading"}) do
            local ok,value=pcall(ClientData.get,key)
            if ok and type(value)=="table" and (value.sender or value.recipient or value.sender_offer or value.recipient_offer) then
                return value,"FOUND"
            end
            if not ok or (value~=nil and value~=false) then failed=true end
        end
        return nil,failed and "ERROR" or "ABSENT"
    end)
    if status~="FOUND" and status~="ABSENT" and status~="ERROR" then return nil,"ERROR" end
    if status=="FOUND" then Runtime.lastTrustedTrade=trade end
    return trade,status
end

-- The independent barrier survives GUI shutdown, but every worker it owns
-- has a handle, one deadline and a finish path tied to the original trade.
function Runtime.ownsAcceptance(key)
    local request=Runtime.acceptPending
    if request and request.key==key and request.started then return true end
    local existing=ENV.__AM_ANALYZER_CANCELLATION
    return existing and existing.key==key and existing.account==LocalPlayer.UserId and existing.botOwned==true or false
end

function Runtime.beginAcceptanceCancellation(reason,expectedContext)
    local live,readStatus=Runtime.readCancellationTrade()
    if readStatus=="ERROR" then live=Runtime.lastTrustedTrade end
    local mine,_,_,partner=getTradeSides(live)
    local key=Runtime.tradeKey(live,partner)
    if not mine or not key or (expectedContext and expectedContext.key~=key) then return end
    if not Runtime.ownsAcceptance(key) then return end
    local request=Runtime.acceptPending
    local existing=ENV.__AM_ANALYZER_CANCELLATION
    local inherited=existing and existing.key==key and existing.account==LocalPlayer.UserId
    if not accepted(mine) and not Runtime.tradeInConfirmation(live)
        and not (request and request.key==key and request.started) and not State.firstAcceptSentAt
        and not inherited then return end
    if existing and existing.key==key and existing.version==71 and existing.botOwned==true and not existing.quarantined then
        existing.owners[Runtime]=true
        Runtime.stopAcceptance=existing existing.tick() return
    end
    if existing and type(existing.finish)=="function" then existing.finish() end
    local native=Runtime.nativeTask or task
    local uncertain=request and request.key==key and request.started and not request.observed
    local pending={version=71,botOwned=true,key=key,account=LocalPlayer.UserId,since=os.clock(),reason=reason,calls={},jobs={},
        mustClose=uncertain==true or (existing and existing.key==key and existing.mustClose==true),
        riskUntil=math.max(os.clock()+12,uncertain and (num(request.expires) or 0) or 0,
            inherited and (num(existing.riskUntil) or 0) or 0)}
    pending.owners=setmetatable({[Runtime]=true},{__mode="k"})
    ENV.__AM_ANALYZER_CANCELLATION,Runtime.stopAcceptance=pending,pending
    local function current()
        if pending.finished or ENV.__AM_ANALYZER_CANCELLATION~=pending or pending.account~=LocalPlayer.UserId then return nil,nil,"REPLACED" end
        local trade,status=Runtime.readCancellationTrade()
        if status~="FOUND" then return nil,nil,status end
        local own,_,_,other=getTradeSides(trade)
        local liveKey=Runtime.tradeKey(trade,other)
        if not own or not liveKey then return nil,nil,"ERROR" end
        if liveKey~=pending.key then return nil,nil,"REPLACED" end
        return trade,own,"FOUND"
    end
    local function cancel(thread)
        if type(thread)~="thread" or thread==coroutine.running() then return false end
        Runtime.cancelBounded(thread)
        pending.jobs[thread]=nil
        return coroutine.status(thread)=="dead"
    end
    local function launch(fn)
        local function run()
            local thread=coroutine.running()
            pending.jobs[thread]=true
            local ok,why=pcall(fn)
            pending.jobs[thread]=nil
            if not ok then pending.lastError=tostring(why) Runtime.recordPermissionError(why) end
        end
        local thread
        if type(native.spawn)=="function" then thread=native.spawn(run)
        else thread=coroutine.create(run) coroutine.resume(thread) end
        if type(thread)=="thread" and coroutine.status(thread)~="dead" then pending.jobs[thread]=true end
        return thread
    end
    function pending.finish()
        if pending.finished then return end
        pending.finished=true
        if ENV.__AM_ANALYZER_CANCELLATION==pending then ENV.__AM_ANALYZER_CANCELLATION=nil end
        for owner in pairs(pending.owners) do
            if owner.stopAcceptance==pending then owner.stopAcceptance=nil end
        end
        table.clear(pending.owners)
        if Runtime.acceptPending and Runtime.acceptPending.key==pending.key then Runtime.acceptPending=nil end
        if State.unacceptRequired and State.unacceptRequired.key==pending.key then
            State.unacceptRequired=nil Runtime.clearAcceptState()
        end
        for thread in pairs(table.clone(pending.jobs)) do cancel(thread) end
        table.clear(pending.jobs)
    end
    local function permitted()
        local trade,_,status=current()
        -- An unscoped cancellation cannot be authorized by an old snapshot.
        -- Keep the barrier while reads fail, and send only after live identity
        -- proves that this is still the same trade.
        return status=="FOUND" and trade~=nil
    end

    local function issue(operation)
        local previous=pending.calls[operation]
        if previous and (previous.permissionDenied or not previous.done or os.clock()-previous.since<2) then return end
        local call={since=os.clock(),done=false}
        pending.calls[operation]=call
        call.thread=launch(function()
            local function allowed() return permitted()==true end
            local remote=Runtime.resolveTradeRemote(operation,allowed)
            if remote and Runtime.deniedRemotes and Runtime.deniedRemotes[remote] then call.permissionDenied=true call.done=true return end
            if not remote or not allowed() then call.done=true return end
            local function send()
                local endpoint,receiver
                if typeof(remote)=="Instance" then
                    receiver=remote
                    if remote:IsA("RemoteEvent") then endpoint=remote.FireServer
                    elseif remote:IsA("RemoteFunction") then endpoint=remote.InvokeServer end
                elseif type(remote)=="function" then endpoint=remote
                elseif type(remote)=="table" then
                    receiver=remote
                    if type(remote.FireServer)=="function" then endpoint=remote.FireServer
                    elseif type(remote.InvokeServer)=="function" then endpoint=remote.InvokeServer end
                end
                if type(endpoint)~="function" or not allowed() then return false end
                call.started=true
                if receiver then return endpoint(receiver) end
                return endpoint()
            end
            local ok,why,detail
            if typeof(remote)=="Instance" then ok,why,detail=pcall(send)
            else
                -- A Lua wrapper may wait before sending. Never resume such a
                -- wrapper after its first yield into a different trade.
                ok,why,detail=Runtime.atomicCheck(function() return pcall(send) end)
            end
            call.permissionDenied=Runtime.observeProtectedResult(table.pack(ok,why,detail),remote)
            if ok==false and Runtime.staleRemoteFailure(remote,why) then Runtime.invalidateTradeRemote(remote) end
            call.done=true
        end)
    end
    function pending.tick()
        if pending.finished then return end
        local trade,own,status=current()
        if status~="ERROR" and not trade then pending.finish() return end
        for _,call in pairs(pending.calls) do
            if not call.done and os.clock()-call.since>=8 then
                if cancel(call.thread) then call.done=true call.timedOut=true end
            end
        end
        if status=="ERROR" then return end
        local isAccepted=accepted(own) or Runtime.tradeInConfirmation(trade)
        if not pending.mustClose and not isAccepted and os.clock()>=pending.riskUntil then pending.finish() return end
        if isAccepted or pending.mustClose then issue("Unaccept") end
        trade,own,status=current()
        if status=="ERROR" then return end
        if not trade then pending.finish() return end
        isAccepted=accepted(own) or Runtime.tradeInConfirmation(trade)
        -- Decline is an additional fallback, never a replacement for Unaccept.
        if os.clock()-pending.since>=12 and (isAccepted or pending.mustClose) then issue("Decline") end
        trade,own,status=current()
        if status=="ERROR" then return end
        if not trade or (not pending.mustClose and not accepted(own) and not Runtime.tradeInConfirmation(trade)
            and os.clock()>=pending.riskUntil) then pending.finish() end
    end
    pending.tick()
    if ENV.__AM_ANALYZER_CANCELLATION==pending and type(native.spawn)=="function" then
        pending.worker=launch(function()
            while ENV.__AM_ANALYZER_CANCELLATION==pending and not pending.finished do
                pending.tick()
                if not pending.finished then native.wait(.25) end
            end
        end)
    end
end


function Runtime.onTradeReadError()
    local trusted = Runtime.lastTrustedTrade
    local mine, _, _, partner = getTradeSides(trusted)
    local key = Runtime.tradeKey(trusted, partner)
    if not mine or not key then return end
    local existing = ENV.__AM_ANALYZER_CANCELLATION
    if existing and existing.key == key then return end
    Runtime.beginAcceptanceCancellation("Trade data unreadable", {key=key})
end

function Runtime.requestStopAcceptance()
    Runtime.beginAcceptanceCancellation("Auto Trade disabled")
end

function Runtime.finishStopAcceptance()
    local pending=ENV.__AM_ANALYZER_CANCELLATION
    if not pending then return end
    if pending.version==71 and pending.botOwned==true and not pending.quarantined then
        pending.owners[Runtime]=true
        Runtime.stopAcceptance=pending
        pending.tick()
        return
    end
    if not Runtime.ownsAcceptance(pending.key) then
        for thread in pairs(pending.jobs or {}) do Runtime.cancelBounded(thread) end
        pending.finished=true
        if ENV.__AM_ANALYZER_CANCELLATION==pending then ENV.__AM_ANALYZER_CANCELLATION=nil end
        return
    end
    -- Never invoke an unbounded callback inherited from an older copy.
    pending.tick=function() Runtime.finishStopAcceptance() end
    local live,status=Runtime.readCancellationTrade()
    if status=="ERROR" then return end
    local _,_,_,partner=getTradeSides(live)
    if not live or pending.account~=LocalPlayer.UserId or Runtime.tradeKey(live,partner)~=pending.key then
        if ENV.__AM_ANALYZER_CANCELLATION==pending then ENV.__AM_ANALYZER_CANCELLATION=nil end
        return
    end
    Runtime.beginAcceptanceCancellation("Recovered legacy cancellation",{key=pending.key})
end

function Runtime.cancellationPending(key)
    Runtime.finishStopAcceptance()
    local pending = ENV.__AM_ANALYZER_CANCELLATION
    return pending and pending.key == key
end

function Runtime.pruneDisallowed(trade)
    local context=Runtime.captureTrade(trade)
    local live,_,mine=Runtime.liveContext(context,true,false)
    if not live or Runtime.tradeInConfirmation(live) then return false end
    local remove,keep={},{}
    for _,item in pairs(getOfferItems(mine)) do
        local name=getItemName(item)
        local forbidden=not isAllowed(name,item) or itemLocked(item)
        local data
        if not forbidden and Runtime.offerPricesReady({items={item}},nil) then
            data=effectiveItemValue(item)
            local belowMinimum=data.known and not data.newIgnored and data.value<activeMinItemValue("mine")
                and not Runtime.bypassOwnMinimum(item,data.name)
            forbidden=belowMinimum or not data.known or data.newIgnored or data.estimated
                or DemandPolicy.ownAnalysisReason(data.analysis)~=nil
        end
        if forbidden then remove[#remove+1]=tostring(itemUID(item))
        else keep[#keep+1]={uid=tostring(itemUID(item)),value=data and data.value or math.huge} end
    end
    table.sort(keep,function(a,b) if a.value==b.value then return a.uid<b.uid end return a.value>b.value end)
    local limit=math.clamp(math.floor(num(Settings.maxOurItems) or 18),1,18)
    for n=limit+1,#keep do remove[#remove+1]=keep[n].uid end
    if #remove==0 then return true end
    if not unaccept(mine,context) then return false end
    for _,uid in ipairs(remove) do
        Runtime.task.wait(math.max(.1,tonumber(Settings.itemActionDelay) or .85))
        live,_,mine=Runtime.liveContext(context,false,false)
        if not live or Runtime.tradeInConfirmation(live) or accepted(mine) then return false end
        local ok,result=removeOurItem(uid)
        if not Runtime.liveContext(context,false,false) or not ok or result==false then return false end
        local observed=false
        for _=1,31 do
            live,_,mine=Runtime.liveContext(context,false,false)
            if not live or Runtime.tradeInConfirmation(live) or accepted(mine) then return false end
            if not currentUIDSet(mine)[uid] then observed=true break end
            Runtime.task.wait(.1)
        end
        if not observed then setTestStatus("REMOVE NOT OBSERVED - RETRY",C.YELLOW) return false end
    end
    State.optimizedSignature,State.optimizedOurSignature=nil,nil
    State.acceptReadySignature,State.acceptReadySince=nil,nil
    State.changedAt=os.clock()
    return false
end


--============================================================

-- TRADE EVALUATION
--============================================================

local function evaluateTrade(
    myOffer,
    theirOffer
)

    local mine =
        evaluateOffer(
            myOffer,
            {
                demandSide = Settings.autoTrade and "mine" or nil,

                allowEstimated =
                    Settings.allowEstimatedOwnPets
                    == true,

                minValue =
                    activeMinItemValue("mine"),

                -- Never hide value that WE are giving. Below-min OUR items
                -- remain counted for W/F/L, then automated modes block them.
                ignoreBelowMin =
                    false,

                -- OUR Common/custom-junk pets stay fully counted and may
                -- bypass MY MIN so the bot can unload them faster.
                bypassOwnMinimumForUnwanted =
                    true,
            }
        )

    local ownThreeStar = Settings.autoTrade and DemandPolicy.hasOwnThreeStar(mine) or false
    local theirs =
        evaluateOffer(
            theirOffer,
            {
                demandSide = Settings.autoTrade and "theirs" or nil,
                ownThreeStar = ownThreeStar,

                minValue =
                    activeMinItemValue("theirs"),

                -- THEIR exact items below the selected floor do not count
                -- toward THEM TOTAL.
                ignoreBelowMin =
                    true,

                -- Listed eggs are worth 0 only on THEIR side.
                ignoreIncomingEggs = true,

                -- Only owner-listed incoming pets require Fly/Ride.
                -- Unlisted NP/Neon/Mega pets keep their ordinary Demand credit.
                ignoreUnwantedIncomingNoPotion =
                    true,
            }
        )

    local result = {

        mine =
            mine,

        ownThreeStar = ownThreeStar,

        theirs =
            theirs,

        blocked =
            false,

        valid =
            false,

        reason =
            nil,

        profit =
            nil,
    }

    if mine.numericError or theirs.numericError
        or num(mine.total) == nil or num(theirs.total) == nil
        or num(mine.effectiveTotal) == nil or num(theirs.effectiveTotal) == nil then
        result.blocked, result.reason = true, "INVALID VALUE TOTAL"
        return result
    end
    if mine.integrityError or theirs.integrityError then
        result.blocked, result.reason = true, "DUPLICATE ITEM UID"
        return result
    end

    if
        mine.hardBlocked > 0 or theirs.hardBlocked > 0
    then

        result.blocked =
            true

        result.reason =
            "BLOCKED ITEM • TRIKE STROLLER"

        return result
    end

    -- Never turn an outgoing excluded item into a free gift, including in
    -- manual W/F/L. The controller prunes it before it can accept a trade.
    for _,row in ipairs(mine.items) do
        if Runtime.isExcludedTradeItem(row.raw) then
            result.blocked,result.reason=true,"OUR EXCLUDED ITEM • "..getItemName(row.raw)
            return result
        end
    end

    if Settings.autoTrade then
        if countOfferItems(myOffer) > math.clamp(math.floor(num(Settings.maxOurItems) or 18), 1, 18) then
            result.blocked, result.reason = true, "OUR OFFER EXCEEDS MAX ITEMS"
            return result
        end
        for _, offer in ipairs({myOffer, theirOffer}) do
            for _, item in pairs(getOfferItems(offer)) do
                if not Runtime.instanceUID(item) then
                    result.blocked, result.reason = true, "MISSING UNIQUE ITEM ID"
                    return result
                end
            end
        end
    end

    if Settings.autoTrade and not Runtime.offerPricesReady(myOffer,theirOffer) then
        result.blocked = true
        result.reason = "AMVGG UPDATE FAILED • FRESH PRICES REQUIRED"
        return result
    end

    if Settings.autoTrade then
        for _, row in ipairs(mine.items) do
            if not isAllowed(row.data.name, row.raw) then
                result.blocked, result.reason = true, "OUR ITEM NOT ALLOWED"
                return result
            end
        end
    end

    -- A catalog entry excluded by the new-item window cannot become a free
    -- outgoing item. Both Accept and Confirm recheck this condition.
    if mine.newIgnored > 0 then
        result.blocked = true
        result.reason = Settings.autoTrade and "OUR NEW ITEM • AUTO ACCEPT BLOCKED" or "OUR NEW ITEM • W/F/L UNAVAILABLE"
        return result
    end

    if
        mine.unknown > 0
        or theirs.unknown > 0
    then

        result.blocked =
            true

        result.reason =
            "UNKNOWN"

        return result
    end

    if Settings.autoTrade and (mine.demandUnknown > 0 or theirs.demandUnknown > 0) then
        result.blocked = true
        result.reason = "DEMAND UNKNOWN"
        return result
    end

    -- AUTO TRADE must never ACCEPT while our side contains a unit
    -- below MY/ALL minimum. The optimizer/showcase already filters these out,
    -- so this mainly protects against a manual/stale item in the offer.
    if
        Settings.autoTrade
        and mine.belowMin > 0
    then

        result.blocked =
            true

        result.reason =
            "OUR ITEM < MIN VALUE"

        return result
    end

    -- CRITICAL AUTO-TRADE SAFETY:
    -- Never make a real trade decision from fallback multipliers such as
    -- regularValue*0.70 or megaValue*0.88. Those are not AMVGG's exact
    -- potion/variant values and can be very far from the calculator.
    if
        Settings.autoTrade
        and (
            mine.estimated > 0
            or theirs.estimated > 0
        )
    then

        result.blocked =
            true

        result.reason =
            "ESTIMATED VARIANT • EXACT VALUE REQUIRED"

        return result
    end

    if
        Settings.blockEstimated
        and (
            theirs.estimated > 0
            or (
                mine.estimated > 0
                and not Settings.allowEstimatedOwnPets
            )
        )
    then

        result.blocked =
            true

        result.reason =
            "ESTIMATED"

        return result
    end

    result.profit =
        profitPercent(
            mine.total,
            theirs.total
        )

    if mine.total > 0 and result.profit == nil then
        result.blocked, result.reason = true, "INVALID VALUE PROFIT"
        return result
    end
    if Settings.autoTrade then
        result.valid = mine.total > 0
            and mine.total <= theirs.effectiveTotal + 0.000000001
    elseif result.profit then

        result.valid =

            result.profit
            >= (num(Settings.minProfitPercent) or 10)
    end

    return result
end


--============================================================
-- SECURE ACCEPT / CONFIRM
--============================================================

-- Used only to preserve an already valid offer. Accept still runs the full
-- secureAccept path, including fresh prices, ownership proof and dispatch gates.
function Runtime.partnerAcceptedValue(trade, expectedContext)
    local context=expectedContext or Runtime.captureTrade(trade)
    local live,_,mine,theirs=Runtime.liveContext(context,true,true)
    if not live or not Runtime.offerAccepted(theirs) then return nil end
    local evaluation=evaluateTrade(mine,theirs)
    live,_,mine,theirs=Runtime.liveContext(context,true,true)
    if not live or not Runtime.offerAccepted(theirs) or evaluation.blocked or not evaluation.valid then return nil end
    return evaluation,live,mine,theirs
end

local function secureAccept(trade, myOffer, theirOffer, expectedContext)
    if not Runtime.storageReady() then unaccept(myOffer,expectedContext or Runtime.captureTrade(trade)) return false end
    if expectedContext and not Runtime.liveContext(expectedContext, true, true) then return false end
    local context = Runtime.captureTrade(trade)
    local live, _, mine, theirs = Runtime.liveContext(context, true, true)
    if not live or fullSignature(mine, theirs) ~= fullSignature(myOffer, theirOffer) then return false end
    if Runtime.cancellationPending(context and context.key) then return false end
    if State.declineRequested then return false end
    if State.unacceptRequired then unaccept(mine,context) return false end
    Runtime.observeFirstAccept(live, mine)
    local evaluation = evaluateTrade(mine, theirs)
    live, _, mine, theirs = Runtime.liveContext(context, true, true)
    if not live or not Settings.autoTrade or Runtime.cancellationPending(context.key) then return false end
    if evaluation.blocked or not evaluation.valid then unaccept(mine,context) return false end
    local proof = Runtime.ownOfferProof(context, mine)
    if not proof then
        live, _, mine = Runtime.liveContext(context, true, true)
        if live then unaccept(mine,context) end
        return false
    end
    live, _, mine, theirs = Runtime.liveContext(context, true, true)
    if not live then return false end
    local currentEvaluation = evaluateTrade(mine, theirs)
    live, _, mine, theirs = Runtime.liveContext(context, true, true)
    if not live or not Settings.autoTrade or Runtime.cancellationPending(context.key) then return false end
    if currentEvaluation.blocked or not currentEvaluation.valid then unaccept(mine,context) return false end
    local signature = fullSignature(mine, theirs)

    if Runtime.tradeInConfirmation(live) then
        if State.acceptedSignature and State.acceptedSignature ~= signature then unaccept(mine,context) return false end
        if State.firstAcceptSignature ~= signature or not State.firstAcceptAt then
            -- A genuinely unobserved/manual first acceptance may be recovered.
            -- A failed cancellation is kept behind unacceptRequired above.
            State.acceptedSignature, State.firstAcceptSignature = signature, signature
            State.firstAcceptAt, State.confirmWaitLoggedSignature = os.clock(), nil
        end
        local requiredDelay = math.max(0, tonumber(Settings.secondConfirmDelay) or 10)
        local remaining = requiredDelay - (os.clock() - (State.confirmationAt or os.clock()))
        if remaining > 0 then
            setTestStatus(string.format("SECOND STAGE • CONFIRM IN %.1fs", remaining), C.YELLOW)
            return true
        end
        live, _, mine, theirs = Runtime.liveContext(context, true, true)
        if not live or not Runtime.tradeInConfirmation(live) or State.unacceptRequired or State.declineRequested then return false end
        local final = evaluateTrade(mine, theirs)
        live, _, mine, theirs = Runtime.liveContext(context, true, true)
        if not live or not Settings.autoTrade or Runtime.cancellationPending(context.key) then return false end
        if final.blocked or not final.valid then unaccept(mine,context) return false end
        proof = Runtime.ownOfferProof(context, mine)
        if not proof then if Runtime.liveContext(context,true,true) then unaccept(mine,context) end return false end
        live, _, mine, theirs = Runtime.liveContext(context, true, true)
        if not live or not Runtime.tradeInConfirmation(live) or State.unacceptRequired or State.declineRequested then return false end
        local latest = evaluateTrade(mine, theirs)
        live, _, mine, theirs = Runtime.liveContext(context, true, true)
        if not live or not Runtime.tradeInConfirmation(live) or Runtime.cancellationPending(context.key)
            or State.unacceptRequired or State.declineRequested then return false end
        if latest.blocked or not latest.valid then unaccept(mine,context) return false end
        if confirmed(mine) then State.confirmPending = nil return true end
        local pending = State.confirmPending
        if pending and (pending.key ~= context.key or pending.signature ~= signature) then
            unaccept(mine,context)
            return false
        end
        if pending then
            if os.clock() - pending.since >= 12 then
                setTestStatus("CONFIRM NOT OBSERVED • DECLINING", C.RED)
                decline(context)
                return false
            end
            if (pending.attempts or 0) >= 3 or os.clock() - pending.lastAttempt < 2 then
                setTestStatus("CONFIRM SENT • WAIT LIVE RESULT", C.YELLOW)
                return true
            end
        end
        if not TradeRemote.Confirm then return false end
        if not pending then pending = {key=context.key, signature=signature, since=os.clock()} State.confirmPending = pending end
        pending.lastAttempt = os.clock()
        local attempt = {}
        local ok, result = Runtime.invokeRemote(TradeRemote.Confirm, {context=context, proof=proof, confirmation=true, attemptRecord=attempt})
        if attempt.started then pending.attempts = (pending.attempts or 0) + 1 end
        if not Runtime.liveContext(context, true, true) then return false end
        if not ok or result == false then testLog("CONFIRM FAILED") return false end
        if State.confirmPending ~= pending then return false end
        pending.acknowledged = true
        testLog("SECOND CONFIRM SENT AFTER STAGE DELAY", requiredDelay, "SECONDS • ATTEMPT", pending.attempts or 0)
        return true
    end

    if not accepted(mine) then
        if State.firstAcceptSignature == signature and State.firstAcceptAt then
            if os.clock() - (State.firstAcceptSentAt or State.firstAcceptAt) >= 12 then decline(context) return false end
            setTestStatus("ACCEPT SENT • WAIT LIVE RESULT", C.YELLOW)
            return true
        end
        if not TradeRemote.Accept then return false end
        if not Runtime.liveContext(context, true, true) or not Runtime.ownProofCurrent(proof,mine) then return false end
        local request = {key=context.key, signature=signature, since=os.clock(), expires=os.clock()+30}
        Runtime.acceptPending = request
        local ok, result = Runtime.invokeRemote(TradeRemote.Accept, {context=context, proof=proof, acceptRecord=request, confirmation=false})
        request.done, request.acknowledged = true, ok and result ~= false
        if not request.started or (ok and result==false) then
            if Runtime.acceptPending == request then Runtime.acceptPending=nil end
        end
        local current, _, freshMine = Runtime.liveContext(context, true, true)
        if not current then
            local same = AMVGG.loading and Runtime.liveContext(context,true,false)
                and Runtime.offerPriceSignature(mine,theirs)==context.priceSignature
                and Runtime.policySignature()==context.policy and Runtime.newPolicySignature()==context.newPolicy
            if same and request.started and not (ok and result==false) then
                State.acceptedSignature,State.firstAcceptSignature=signature,signature
                State.firstAcceptAt,State.firstAcceptSentAt=os.clock(),os.clock()
                State.firstAcceptObserved=false
                setTestStatus("ACCEPT SENT • WAIT PRICE REFRESH",C.YELLOW)
                return false
            end
            if request.started then Runtime.beginAcceptanceCancellation("Accept interrupted", context) end
            -- If the same trade survived but changed during the reply, require
            -- an observed first-stage reset before any later confirmation.
            local changed = getTrade()
            local changedMine, _, _, changedPartner = getTradeSides(changed)
            if changedMine and Runtime.tradeKey(changed, changedPartner) == context.key
                and AutoTradeGeneration == context.generation then
                State.unacceptRequired = {key = context.key, since = os.clock()}
            end
            return false
        end
        if not ok or result == false then
            if request.started and not ok then Runtime.beginAcceptanceCancellation("Accept result unknown", context) end
            Runtime.clearAcceptState()
            testLog("FIRST ACCEPT FAILED")
            return false
        end
        State.acceptedSignature, State.firstAcceptSignature = signature, signature
        State.firstAcceptAt, State.confirmWaitLoggedSignature = os.clock(), nil
        State.firstAcceptSentAt, State.firstAcceptObserved = os.clock(), false
        Runtime.observeFirstAccept(current, freshMine)
        testLog("FIRST ACCEPT SENT")
    elseif State.firstAcceptSignature ~= signature or not State.firstAcceptAt then
        State.acceptedSignature, State.firstAcceptSignature = signature, signature
        State.firstAcceptAt, State.confirmWaitLoggedSignature = os.clock(), nil
    end
    return true
end

--============================================================
-- SHOWCASE
--============================================================

local function showcase(myOffer)
    if countOfferItems(myOffer)>0 then return true,"OBSERVED" end
    if not TradeRemote.Add then return false,"REMOTE MISSING" end
    local context=Runtime.captureTrade(getTrade())
    if not context or not Runtime.liveContext(context,true,true) then return false,"TRADE_CHANGED" end
    local pending=State.showcasePending
    if pending then
        if pending.key~=context.key then State.showcasePending=nil return false,"TRADE_CHANGED" end
        local mine=getTradeSides(getTrade())
        if currentUIDSet(mine)[pending.uid] then State.showcasePending=nil return true,"OBSERVED" end
        if os.clock()<pending.untilAt then return false,"PENDING" end
        local tried=State.showcaseAttempts and State.showcaseAttempts[pending.uid]
        if tried then tried.nextAt=math.max(tried.nextAt,os.clock()+2) end
        State.showcasePending=nil
    end
    -- Always retry the highest eligible value; a cooldown is never permission
    -- to showcase a cheaper item. Re-read inventory and values each attempt.
    local candidates=valuedInventory()
    if not Runtime.liveContext(context,true,true) then return false,"TRADE_CHANGED" end
    local candidate=candidates[1]
    if not candidate then return false,"EXHAUSTED" end
    State.showcaseAttempts=State.showcaseAttempts or {}
    local uid=tostring(candidate.uid)
    local attempt=State.showcaseAttempts[uid] or {count=0,nextAt=0}
    if attempt.count>=3 then return false,"HIGHEST_UNAVAILABLE" end
    if os.clock()<attempt.nextAt then return false,"PENDING" end
    attempt.nextAt=os.clock()+2
    State.showcaseAttempts[uid]=attempt
    local dispatch={}
    local ok,result=addOurItem(candidate.uid,dispatch)
    if dispatch.started then
        attempt.count+=1
        State.showcaseTried[uid]=true
        testLog("SHOWCASE HIGHEST",candidate.name,candidate.variant,"VALUE",valueText(candidate.value),"ATTEMPT",attempt.count)
    end
    if not Runtime.liveContext(context,false,true) then return false,"TRADE_CHANGED" end
    local mine=getTradeSides(getTrade())
    if currentUIDSet(mine)[uid] then return true,"OBSERVED" end
    if ok and result~=false then State.showcasePending={key=context.key,uid=uid,untilAt=os.clock()+4}
    elseif Runtime.uncertainResult(result) then State.showcasePending={key=context.key,uid=uid,untilAt=os.clock()+30} end
    testLog("SHOWCASE HIGHEST NOT OBSERVED",candidate.name,"RESULT",tostring(result),"CHEAPER FALLBACK DISABLED")
    return false,ok and result~=false and "PENDING" or "FAILED"
end


testLog(
    "SETTINGS AUTO TRADE READY",
    "AUTO TRADE CONTROLS MOVED TO SETTINGS"
)

testLog(
    "ASK ADD TIMEOUT =",
    Settings.addTimeout,
    "SEC • RESETS WHEN PARTNER CHANGES OFFER"
)

testLog(
    "UNKNOWN BLOCK TIMEOUT =",
    Settings.unknownBlockTimeout,
    "SEC"
)

testLog(
    "THEIR JUNK FILTER =",
    Settings.excludeUnwantedIncomingNoPotion
    and "ON"
    or "OFF"
)

testLog(
    "MIN VALUE",
    "MODE=",
    Settings.minValueMode,
    "MY=",
    valueText(activeMinItemValue("mine")),
    "THEIR=",
    valueText(activeMinItemValue("theirs"))
)

testLog(
    "PARTNER REBUILD DELAY =",
    Settings.partnerRebuildDelay,
    "SEC OF NO CHANGES"
)

testLog(
    "SECOND CONFIRM DELAY =",
    Settings.secondConfirmDelay,
    "SEC"
)

testLog(
    "PLAZA ROUTER =",
    Settings.plazaAutoRoute
    and "ON"
    or "OFF",
    "HOP EVERY",
    Settings.plazaHopMinutes,
    "MIN"
)


--============================================================
-- ACTIVE AUTO TRADE
--============================================================

-- Only the greeting and native quick-chat messages remain here.
-- No partner inventory request, inventory observer or Suggest Item worker.
function Runtime.uncertainResult(reason)
    reason=tostring(reason or "")
    return reason:find("TIMEOUT",1,true)~=nil or reason:find("CANCEL",1,true)~=nil or reason:find("BUSY",1,true)~=nil or reason:find("UNCERTAIN",1,true)~=nil
end

InventoryFlow = {}
do
    local MainState = State
    local previous = ENV.__AM_ANALYZER_INVENTORY_FLOW
    if type(previous) == "table" and type(previous.stop) == "function" then pcall(previous.stop, "inventory automation removed") end
    ENV.__AM_ANALYZER_INVENTORY_FLOW = InventoryFlow
    Runtime.flow = InventoryFlow
    function InventoryFlow.stop(reason)
        if reason == "trade state reset" or reason == "partner changed inside current trade" or not Runtime.alive() then
            InventoryFlow.greetedTrade, InventoryFlow.greetingAttempt = nil, nil
        elseif InventoryFlow.greetingAttempt and InventoryFlow.greetingAttempt.busy then
            InventoryFlow.greetingAttempt.busy, InventoryFlow.greetingAttempt.uncertain = false, true
        end
    end
    function InventoryFlow.engaged() return false end
    function InventoryFlow.holdAccept() return false end
local function identity(value)
    local id = Runtime.playerID(value)
    if id then return id, playerName(value) end
    if type(value) == "string" then
        local player = Players:FindFirstChild(value)
        if player and player.ClassName == "Player" then return Runtime.playerID(player), player.Name end
    end
end

    function InventoryFlow.sendQuickChat(partner,index,fallback)
        if not Settings.autoTrade or not Settings.chatRequests then return false,"CHAT CANCELLED" end
        local live=getTrade()
        local context=live and Runtime.captureTrade(live)
        if not context or not Runtime.liveContext(context,false,false) or not Settings.autoTrade or not Settings.chatRequests then return false,"CHAT CANCELLED" end
        if TradeRemote.QuickChat then
            local _,_,_,other=getTradeSides(live)
            local id,name=identity(partner)
            if not id or identity(other)~=id or Runtime.tradeID(live)~=MainState.tradeID then return false,"CHAT CANCELLED" end
            local target=typeof(partner)=="Instance" and partner or (name and Players:FindFirstChild(name)) or Players:GetPlayerByUserId(id)
            if not target or target.ClassName~="Player" or target.UserId~=id then return false,"CHAT TARGET UNAVAILABLE" end
            local ok,result=Runtime.invokeRemote(TradeRemote.QuickChat,{context=context,mine=false,prices=false,chat=true},target,index)
            if ok and result~=false then return true end
            if Runtime.uncertainResult(result) or not Runtime.liveContext(context,false,false) then return false,result end
        end
        if not Runtime.liveContext(context,false,false) or not Settings.autoTrade or not Settings.chatRequests then return false,"CHAT CANCELLED" end
        return sendChat(fallback,context)
    end

    function Runtime.sendAddRequest(partner, context, slot, signature)
        if not Settings.chatRequests then return false, nil end
        if not Runtime.liveContext(context, true, false) then return false, nil end
        MainState.chatAskAttempts = MainState.chatAskAttempts or {}
        local key = context.key .. "|" .. signature
        local attempt = MainState.chatAskAttempts[slot]
        if not attempt or attempt.key ~= key then
            attempt = {key=key, count=0, nextAt=0, since=os.clock()}
            MainState.chatAskAttempts[slot] = attempt
        end
        if attempt.sent then return true, attempt end
        if attempt.busy or attempt.uncertain or attempt.count >= 3 or os.clock() < attempt.nextAt then return false, attempt end
        attempt.busy, attempt.count = true, attempt.count + 1
        local ok, reason = InventoryFlow.sendQuickChat(partner, 4, "please add +")
        attempt.busy, attempt.nextAt = false, os.clock() + 2
        attempt.reason = reason
        if ok then attempt.sent = true
        elseif Runtime.uncertainResult(reason) then attempt.uncertain = true end
        if not Runtime.liveContext(context, true, false) or not MainState.chatAskAttempts
            or MainState.chatAskAttempts[slot] ~= attempt then return false, nil end
        if not ok then testLog("ASK CHAT FAILED", attempt.count, reason or "DELIVERY REJECTED") end
        return ok, attempt
    end

    function InventoryFlow.step(trade,partner)
        if not Settings.autoTrade or not Settings.chatRequests then return false end
        local key=MainState.tradeID
        if not key or InventoryFlow.greetedTrade==key then return false end
        if os.clock()-(MainState.tradeStarted or os.clock())<3 then return false end
        local context=Runtime.captureTrade(trade)
        if not Runtime.liveContext(context,true,true) then return false end
        local attempt=InventoryFlow.greetingAttempt
        if not attempt or attempt.key~=key then attempt={key=key,count=0,nextAt=0} InventoryFlow.greetingAttempt=attempt end
        if attempt.busy or attempt.uncertain or attempt.count>=3 or os.clock()<attempt.nextAt then return false end
        attempt.busy=true attempt.count+=1 attempt.nextAt=os.clock()+2
        local ok,reason=InventoryFlow.sendQuickChat(partner,1,"👋 Lets, trade")
        attempt.busy=false
        -- Preserve the outcome even if prices or our offer changed during send.
        -- A different trade/partner resets this history explicitly.
        if InventoryFlow.greetingAttempt == attempt then
            if ok then InventoryFlow.greetedTrade=key
            elseif Runtime.uncertainResult(reason) then attempt.uncertain=true end
        end
        if not Runtime.liveContext(context,true,true) then return false end
        return false
    end


end


local function manageAutoTrade(trade)
    if not Runtime.storageReady() then
        Runtime.beginAcceptanceCancellation("Saved data unavailable", Runtime.captureTrade(trade))
        setTestStatus("AUTO BLOCKED • RESTORE SAVED SETTINGS / NEW HISTORY", C.RED)
        return
    end
    if not Settings.autoTrade then return end
    if not Runtime.tradeID(trade) then
        setTestStatus("AUTO BLOCKED • MISSING TRADE ID", C.RED)
        return
    end
    local operationContext = Runtime.captureTrade(trade)
    if not Runtime.liveContext(operationContext, true, false) then return end

    local myOffer,
        theirOffer,
        _,
        partner =
        getTradeSides(
            trade
        )

    if
        not myOffer
        or not theirOffer
    then

        return
    end

    local id = Runtime.tradeID(trade)
    if not id then
        setTestStatus("AUTO BLOCKED • MISSING TRADE ID", C.RED)
        return
    end

    if playerName(partner) == LocalPlayer.Name or (State.tradeID == id and State.partner and playerName(State.partner) ~= playerName(partner)) then
        InventoryFlow.stop("partner changed inside current trade")
        return
    end

    if
        State.tradeID
        ~= id
    then

        local oldTarget =
            State.target

        resetState()

        State.target =
            oldTarget

        State.tradeID =
            id

        State.tradeStarted =
            os.clock()

        State.partner =
            partner

        State.changedAt =
            os.clock()

        testLog(
            "TRADE START",
            playerName(
                partner
            )
        )
    end

    if
        os.clock()
        - State.tradeStarted
        > Settings.maxTradeSeconds
    then

        decline(operationContext)
        return
    end

    if State.declineRequested then decline(operationContext) return end
    if State.unacceptRequired then
        if not accepted(myOffer) and not Runtime.tradeInConfirmation(trade) then
            State.unacceptRequired = nil
            Runtime.clearAcceptState()
        elseif os.clock() - State.unacceptRequired.since >= 12 then
            setTestStatus("UNACCEPT TIMED OUT • DECLINING", C.RED)
            decline(operationContext)
            return
        elseif not unaccept(myOffer,operationContext) then
            setTestStatus("WAIT UNACCEPT • RETRY", C.YELLOW)
            return
        end
        if not Runtime.liveContext(operationContext, true, false) then return end
    end

    Runtime.observeFirstAccept(trade, myOffer)
    local policy = Runtime.policySignature()
    if State.policySignature ~= policy then
        local changed = State.policySignature ~= nil
        State.policySignature = policy
        State.optimizedSignature, State.acceptReadySignature, State.acceptReadySince = nil, nil, nil
        if changed then
            State.changedAt = os.clock()
            if not unaccept(myOffer,operationContext) then return end
            if not Runtime.liveContext(operationContext, true, false) then return end
        end
    end

    local ourSignature =
        offerSignature(
            myOffer
        )

    local theirSignature =
        offerSignature(
            theirOffer
        )

    -- Demand/value refreshes and ITEM MINIMUM WIN changes also invalidate
    -- the optimizer target even when the player's item signature is stable.
    local optimizationSignature = Runtime.optimizationKey(theirOffer)
    if State.optimizedOurSignature ~= nil and State.optimizedOurSignature ~= ourSignature then
        State.optimizedSignature, State.optimizedOurSignature = nil, nil
    end

    local signature =
        ourSignature
        .. " >>> "
        .. theirSignature

    -- Any visible trade change invalidates an ACCEPT countdown.
    -- Rebuilds store the observed final own signature. Later manual own
    -- changes invalidate optimization without reacting to our in-flight RPCs.
    if
        State.lastSignature
        ~= signature
    then

        if
            State.acceptedSignature
            and State.acceptedSignature
                ~= signature
        then

            testLog(
                "CHANGED AFTER ACCEPT"
            )

            unaccept(myOffer,operationContext)
                if not Runtime.liveContext(operationContext, true, false) then return end

            if not Runtime.liveContext(operationContext, true, true) or State.unacceptRequired then return end
        end

        State.lastSignature =
            signature

        State.changedAt =
            os.clock()

        State.acceptReadySignature =
            nil

        State.acceptReadySince =
            nil

        State.evaluationLoggedSignature =
            nil
    end

    if
        State.lastTheirSignature
        ~= theirSignature
    then

        local hadPrevious =
            State.lastTheirSignature
            ~= nil

        if countOfferItems(theirOffer) == 0 then
            if hadPrevious and State.lastTheirSignature ~= "" then
                State.emptyTheirSince, State.initialAsk = os.clock(), false
            end
        else
            State.emptyTheirSince = nil
        end
        State.lastTheirSignature =
            theirSignature

        State.theirChangedAt =
            os.clock()

        State.theirRevision =
            (
                State.theirRevision
                or 0
            )
            + 1

        -- Their offer is a new target. Recalculate our whole side.
        State.optimizedSignature =
            nil

        -- Give them a fresh ADD window for every meaningful change.
        State.askStarted =
            nil

        State.askSignature =
            nil

        State.unknownStarted =
            nil

        State.unknownSignature =
            nil

        if hadPrevious then

            testLog(
                "THEIR OFFER CHANGED",
                "REV=",
                State.theirRevision,
                "-> WAIT",
                Settings.partnerRebuildDelay,
                "SEC BEFORE REBUILD"
            )
        end
    end

    State.lastOurSignature =
        ourSignature

    if not Runtime.tradeInConfirmation(trade) and not Runtime.pruneDisallowed(trade) then return end
    if not Runtime.offerPricesReady(myOffer,theirOffer) then
        InventoryFlow.stop("Required price catalog unavailable")
        Runtime.beginAcceptanceCancellation("Required price catalog unavailable",operationContext)
        setTestStatus("REQUIRED AMVGG CATALOG UNAVAILABLE • RETRY REFRESH", C.RED)
        return
    end
    if Runtime.tradeInConfirmation(trade) then
        InventoryFlow.stop("Trade entered confirmation")
        secureAccept(trade, myOffer, theirOffer, operationContext)
        return
    end

    if accepted(myOffer) then
        secureAccept(trade,myOffer,theirOffer,operationContext)
        return
    end
    if accepted(theirOffer) then
        local agreed,live,mine,theirs=Runtime.partnerAcceptedValue(trade,operationContext)
        if agreed then
            State.askStarted,State.askSent=nil,nil
            if State.chatAskAttempts then State.chatAskAttempts.add=nil end
            setTestStatus(string.format("PARTNER ACCEPTED • KEEP OFFER • %.2f%%",agreed.profit),C.GREEN)
            secureAccept(live,mine,theirs,operationContext)
            return
        end
    end
    InventoryFlow.step(trade, partner)
    if not Runtime.liveContext(operationContext, true, false) then return end

    local myCount =
        countOfferItems(
            myOffer
        )

    local theirCount =
        countOfferItems(
            theirOffer
        )

    if myCount==0 and State.showcaseFinished and State.optimizedSignature==nil then
        local stock=Runtime.inventorySignature()
        if stock~=State.showcaseStockSignature then
            State.showcaseFinished=false State.showcaseAttempts={} State.showcaseTried={}
            State.waitForFirstAt,State.showcaseAddedAt,State.initialAsk=nil,nil,nil
        end
    end
    if myCount > 0 or State.optimizedSignature ~= nil then State.showcaseFinished = true end

    -- SHOW MOST EXPENSIVE SAFE ITEM, BUT DO NOT EXPOSE IT INSTANTLY.
    -- The countdown begins when the trade itself starts.
    if myCount == 0 and not State.showcaseFinished then

        local requiredShowcaseDelay =
            math.max(
                0,
                tonumber(
                    Settings.showcaseDelay
                )
                or 5
            )

        local showcaseElapsed =
            os.clock()
            - (State.tradeStarted or os.clock())

        local showcaseRemaining =
            requiredShowcaseDelay
            - showcaseElapsed

        if showcaseRemaining > 0 then

            setTestStatus(
                string.format(
                    "SHOWCASE IN %.1fs",
                    showcaseRemaining
                ),
                C.YELLOW
            )

            return
        end

        setTestStatus(
            "SHOWCASE",
            C.YELLOW
        )

        local added, showcaseReason = showcase(myOffer)
        if not Runtime.liveContext(operationContext, false, false) then return end
        if showcaseReason == "HIGHEST_UNAVAILABLE" then
            setTestStatus("HIGHEST SHOWCASE ITEM UNAVAILABLE • STOP TRADE", C.RED)
            testLog("SHOWCASE STOP", "HIGHEST ITEM FAILED AFTER THREE ATTEMPTS; NO CHEAPER FALLBACK")
            decline(operationContext)
            return
        end
        if added or showcaseReason == "EXHAUSTED" then
            State.showcaseFinished=true State.showcaseStockSignature=Runtime.inventorySignature()
        end
        if showcaseReason == "EXHAUSTED" and not State.waitForFirstAt then State.waitForFirstAt = os.clock() end
        if added and not State.showcaseAddedAt then
            State.showcaseAddedAt =
                os.clock()

            testLog(
                "FIRST ITEM SENT",
                "THEM GET",
                Settings.firstItemTimeout,
                "SECONDS"
            )
        end

        return
    end

    -- If the client replicated our showcase between loops before we recorded
    -- the timestamp, start the first-item window now rather than from trade start.
    if myCount > 0 and not State.showcaseAddedAt then
        State.showcaseAddedAt = os.clock()
    end

    -- WAIT FOR THEM
    if theirCount == 0 then
        if not State.waitForFirstAt then State.waitForFirstAt = os.clock() end

        if not State.initialAsk then
            local sent = Runtime.sendAddRequest(partner, operationContext, "initial", "FIRST:" .. tostring(State.theirRevision))
            if not Runtime.liveContext(operationContext, true, false) then return end
            if sent then
                State.initialAsk = true
                testLog("ASK FIRST ITEM SENT")
            end
        end

        local elapsed =
            os.clock()
            - (
                State.emptyTheirSince
                or State.showcaseAddedAt
                or State.waitForFirstAt
                or State.tradeStarted
                or os.clock()
            )

        setTestStatus(
            "WAIT ITEM "
            .. math.max(
                0,
                math.ceil(
                    Settings.firstItemTimeout
                    - elapsed
                )
            )
            .. "s",
            C.YELLOW
        )

        if
            elapsed
            >= Settings.firstItemTimeout
            and not State.declineSent
        then

            decline(operationContext)
        end

        return
    end

    -- PARTNER OFFER DEBOUNCE. Every add/remove on THEIR side restarts
    -- this full timer. We do not evaluate or rebuild until they have stopped
    -- changing their offer for the whole window.
    local partnerRebuildDelay =
        math.max(
            0,
            tonumber(
                Settings.partnerRebuildDelay
            )
            or 10
        )

    local partnerWaited =
        os.clock()
        - (
            State.theirChangedAt
            or os.clock()
        )

    local partnerRemaining =
        partnerRebuildDelay
        - partnerWaited

    if partnerRemaining > 0 then

        setTestStatus(
            string.format(
                "THEIR OFFER CHANGING • REBUILD IN %.1fs",
                partnerRemaining
            ),
            C.YELLOW
        )

        return
    end

    -- STABILIZE OFFER
    if
        os.clock()
        - State.changedAt
        < Settings.settleSeconds
    then

        setTestStatus(
            "OFFER CHANGING",
            C.YELLOW
        )

        return
    end

    local evaluation =
        evaluateTrade(
            myOffer,
            theirOffer
        )

    if not Runtime.liveContext(operationContext, true, true) then return end
    if evaluation.blocked then

        unaccept(myOffer,operationContext)
            if not Runtime.liveContext(operationContext, true, false) then return end

        -- UNKNOWN gets a dedicated wait window instead of blocking forever.
        -- Any partner add/remove resets this timer through theirSignature.
        if evaluation.reason == "UNKNOWN" or evaluation.reason == "DEMAND UNKNOWN" then

            if
                not State.unknownStarted
                or State.unknownSignature
                    ~= theirSignature
            then

                State.unknownStarted =
                    os.clock()

                State.unknownSignature =
                    theirSignature

                testLog(
                    "BLOCK " .. evaluation.reason,
                    "WAIT",
                    Settings.unknownBlockTimeout,
                    "SECONDS FOR PARTNER CHANGE"
                )
            end

            local unknownElapsed =
                os.clock()
                - State.unknownStarted

            local unknownRemaining =
                math.max(
                    0,
                    math.ceil(
                        Settings.unknownBlockTimeout
                        - unknownElapsed
                    )
                )

            setTestStatus(
                "BLOCK " .. evaluation.reason .. " "
                .. unknownRemaining
                .. "s",
                C.RED
            )

            if
                unknownElapsed
                >= Settings.unknownBlockTimeout
                and not State.declineSent
            then

                testLog(
                    "BLOCK " .. evaluation.reason .. " TIMEOUT -> DECLINE"
                )

                decline(operationContext)
            end

            return
        end

        State.unknownStarted =
            nil

        State.unknownSignature =
            nil

        setTestStatus(
            "BLOCK "
            .. tostring(
                evaluation.reason
            ),
            C.RED
        )

        -- If AMVGG exact potion/variant fields were not found, show every
        -- numeric field we actually received. This lets us map the real
        -- calculator field instead of inventing another percentage.
        if
            evaluation.mine.estimated > 0
            or evaluation.theirs.estimated > 0
        then
            for _, row in ipairs(evaluation.mine.items) do
                dumpEstimatedEntry("OUR EST", row)
            end

            for _, row in ipairs(evaluation.theirs.items) do
                dumpEstimatedEntry("THEIR EST", row)
            end
        end

        return
    end

    State.unknownStarted =
        nil

    State.unknownSignature =
        nil

    if
        evaluation.mine.newIgnored > 0
        or evaluation.theirs.newIgnored > 0
    then

        testLog(
            "NEW <24H IGNORED",
            "YOU=",
            evaluation.mine.newIgnored,
            "THEM=",
            evaluation.theirs.newIgnored
        )
    end

    if
        evaluation.mine.belowMin > 0
        or evaluation.theirs.belowMin > 0
    then

        testLog(
            "MIN VALUE FILTER",
            "MODE=",
            Settings.minValueMode,
            "MY<MIN=",
            evaluation.mine.belowMin,
            "THEIR<MIN IGNORED=",
            evaluation.theirs.belowMin,
            "MY MIN=",
            valueText(
                activeMinItemValue("mine")
            ),
            "THEIR MIN=",
            valueText(
                activeMinItemValue("theirs")
            )
        )
    end

    if
        evaluation.theirs.unwantedIncomingIgnored > 0
    then

        testLog(
            "THEIR LISTED ITEM FILTER",
            "IGNORED=",
            evaluation.theirs.unwantedIncomingIgnored
        )
    end

    if
        State.evaluationLoggedSignature
        ~= signature
    then

        State.evaluationLoggedSignature =
            signature

        testLog(
            "WFL CHECK",
            "OURS=",
            valueText(
                evaluation.mine.total
            ),
            "THEM=",
            valueText(
                evaluation.theirs.total
            ),
            "PROFIT=",
            evaluation.profit
            and string.format(
                "%.2f%%",
                evaluation.profit
            )
            or "?"
        )

        for _, row in ipairs(
            evaluation.mine.items
        ) do
            testLog(
                "  OUR",
                row.data.name,
                getVariant(
                    row.raw
                ),
                "=",
                valueText(
                    row.data.value
                ),
                row.data.estimated
                and "(EST)"
                or "",
                row.ignoredByMin
                and "(<MIN IGNORED)"
                or "",
                row.bypassedOwnMinimum
                and "(OWN JUNK <MIN COUNTED)"
                or "",
                row.data.analysis
                and row.data.analysis.field
                and (
                    "FIELD="
                    .. tostring(
                        row.data.analysis.field
                    )
                )
                or ""
            )
        end

        for _, row in ipairs(
            evaluation.theirs.items
        ) do
            testLog(
                "  THEIR",
                row.data.name,
                getVariant(
                    row.raw
                ),
                "=",
                valueText(
                    row.data.value
                ),
                row.data.estimated
                and "(EST)"
                or "",
                row.ignoredByMin
                and "(<MIN IGNORED)"
                or "",
                row.ignoredIncomingUnwanted
                and (
                    "(THEIR IGNORED "
                    .. tostring(
                        row.ignoredIncomingReason
                        or "JUNK"
                    )
                    .. ")"
                )
                or "",
                row.data.analysis
                and row.data.analysis.field
                and (
                    "FIELD="
                    .. tostring(
                        row.data.analysis.field
                    )
                )
                or ""
            )
        end
    end

    -- Keep a passing offer exactly as agreed. Fill/rebuild our side only when
    -- the current complete offer fails the policy, never to spend extra profit.
    if
        not evaluation.valid and State.optimizedSignature
        ~= optimizationSignature
    then

        if accepted(myOffer) then
            if not unaccept(myOffer,operationContext) then setTestStatus("WAIT UNACCEPT BEFORE REBUILD", C.YELLOW) return end
            if not Runtime.liveContext(operationContext, true, true) then return end
        end
        local desired,
            ourValue,
            cap,
            optimizationError =
            optimizeOurOffer(
                evaluation.theirs.effectiveTotal, nil, nil, evaluation.theirs
            )

        if optimizationError or not Runtime.liveContext(operationContext, true, true) then
            State.optimizedSignature = nil
            return
        end
        if
            #desired > 0
            and ourValue > 0
        then

            testLog(
                "BALANCE TO DEMAND CAP",
                "THEM=",
                valueText(
                    evaluation.theirs.total
                ),
                "CAP=",
                valueText(
                    cap
                ),
                "OURS=",
                valueText(
                    ourValue
                ),
                "RULES=PER ITEM; OWN 3 STAR PROFILE AUTOMATIC"
            )

            for index,
                candidate in ipairs(
                    desired
                )
            do
                testLog(
                    "PICK #"
                    .. index,
                    candidate.isPet
                    and "[PET]"
                    or "[ITEM]",
                    candidate.name,
                    candidate.variant,
                    "=",
                    valueText(
                        candidate.value
                    ),
                    candidate.estimated
                    and "(EST)"
                    or ""
                )
            end

            local rebuildOK,
                rebuildReason =
                rebuildOurOffer(
                    myOffer,
                    desired,
                    theirSignature
                )

            if not rebuildOK then

                State.optimizedSignature =
                    nil

                State.acceptReadySignature =
                    nil

                State.acceptReadySince =
                    nil

                State.changedAt =
                    os.clock()

                setTestStatus(
                    (rebuildReason=="PARTNER_ACCEPT_CHANGED" or rebuildReason=="PARTNER_ACCEPTED_VALID_OFFER")
                    and "PARTNER ACCEPTED • RECHECK CURRENT OFFER" or "THEIR OFFER CHANGED • REBUILD",
                    C.YELLOW
                )

                testLog(
                    "REBUILD INTERRUPTED",
                    tostring(
                        rebuildReason
                        or "UNKNOWN"
                    ),
                    "-> RECALCULATE"
                )

                return
            end

            -- Mark this exact partner offer as successfully balanced.
            State.optimizedSignature = optimizationSignature
            State.optimizedOurSignature = offerSignature(getTradeSides(getTrade()))

            State.acceptReadySignature =
                nil

            State.acceptReadySince =
                nil

            State.changedAt =
                os.clock()

            return
        end

        if myCount > 0 then
            local ok = rebuildOurOffer(myOffer, {}, theirSignature)
            if ok then State.optimizedSignature = optimizationSignature State.optimizedOurSignature = offerSignature(getTradeSides(getTrade())) end
            State.acceptReadySignature, State.acceptReadySince = nil, nil
            State.changedAt = os.clock()
            return
        end
        -- Nothing from our inventory can fit below the current cap.
        -- Remember this partner signature so we do not recalculate it
        -- every frame; a new item from them clears it automatically.
        State.optimizedSignature = optimizationSignature
        State.optimizedOurSignature = offerSignature(myOffer)
    end

    -- A passing current offer needs no balancing. Unaccepted partner offers
    -- retain the configured stable-offer and PRE ACCEPT DELAY checks.
    if evaluation.valid then

        State.askStarted, State.askSent = nil, nil
        if State.chatAskAttempts then State.chatAskAttempts.add = nil end

        local finalSignature =
            fullSignature(
                myOffer,
                theirOffer
            )

        if
            State.acceptReadySignature
            ~= finalSignature
        then

            State.acceptReadySignature =
                finalSignature

            State.acceptReadySince =
                os.clock()

            testLog(
                "PRE ACCEPT CHECK START",
                string.format(
                    "+%.2f%%",
                    evaluation.profit
                )
            )
        end

        local requiredDelay =
            math.max(
                0,
                tonumber(
                    Settings.preAcceptDelay
                )
                or 4
            )

        local waited =
            os.clock()
            - (
                State.acceptReadySince
                or os.clock()
            )

        local remaining =
            requiredDelay
            - waited

        if remaining > 0 then

            setTestStatus(
                string.format(
                    "DEMAND OK • RAW %.2f%% • ACCEPT IN %.1fs",
                    evaluation.profit,
                    remaining
                ),
                C.GREEN
            )

            return
        end

        -- One more complete calculation immediately before ACCEPT.
        local finalCheck =
            evaluateTrade(
                myOffer,
                theirOffer
            )

        if
            finalCheck.blocked
            or not finalCheck.valid
        then

            State.acceptReadySignature =
                nil

            State.acceptReadySince =
                nil

            unaccept(myOffer,operationContext)
                if not Runtime.liveContext(operationContext, true, false) then return end

            testLog(
                "PRE ACCEPT RECHECK FAILED"
            )

            return
        end

        setTestStatus(
            string.format(
                "DEMAND OK • RAW %.2f%%",
                finalCheck.profit
            ),
            C.GREEN
        )

        secureAccept(
            trade,
            myOffer,
            theirOffer,
            operationContext
        )

        return
    end

    unaccept(myOffer,operationContext)
        if not Runtime.liveContext(operationContext, true, false) then return end

    -- ASK ADD: start a fresh inactivity window. If THEIR offer does not
    -- change for the full timeout, decline. A partner add/remove changes
    -- theirSignature and starts a brand-new window after recalculation.
    if State.askSignature ~= theirSignature then
        State.askStarted, State.askSent, State.askSignature = nil, false, theirSignature
    end
    if not State.askSent and Settings.chatRequests then
        local sent, attempt = Runtime.sendAddRequest(partner, operationContext, "add", "ADD:" .. theirSignature)
        if not Runtime.liveContext(operationContext, true, false) then return end
        if sent then
            State.askSent, State.askStarted = true, os.clock()
            testLog("ASK ADD SENT • INACTIVITY WINDOW=", Settings.addTimeout)
        elseif not State.askStarted then
            if attempt and os.clock() - attempt.since >= Settings.addTimeout then decline(operationContext) return end
            local message = attempt and attempt.uncertain and "ASK RESULT UNKNOWN • NO DUPLICATE"
                or attempt and attempt.count >= 3 and "ASK CHAT FAILED • WAITING"
                or "ASK CHAT FAILED • RETRYING"
            setTestStatus(message, C.YELLOW)
            return
        end
    end
    State.askStarted = State.askStarted or os.clock()

    local elapsed =
        os.clock()
        - State.askStarted

    setTestStatus(
        "ASK ADD "
        .. math.max(
            0,
            math.ceil(
                Settings.addTimeout
                - elapsed
            )
        )
        .. "s",
        C.YELLOW
    )

    if
        elapsed
        >= Settings.addTimeout
        and not State.declineSent
    then

        decline(operationContext)
    end
end


--============================================================
-- AUTO TRADE MAIN
--============================================================

local function runAutoTrade()
    Runtime.autoControllerPhase("CHECKING STORAGE")
    if not Runtime.storageReady() then
        local live = getTrade()
        if live then Runtime.beginAcceptanceCancellation("Saved data unavailable", Runtime.captureTrade(live)) end
        setTestStatus("AUTO BLOCKED • RESTORE SAVED SETTINGS / NEW HISTORY", C.RED)
        return
    end
    if getTrade() then PlazaRouter.clearSince = nil end

    local trade, readStatus = getTrade()
    if readStatus == "ERROR" then
        setTestStatus("TRADE READ ERROR • WAITING FOR LIVE DATA", C.YELLOW)
        return
    end

    if trade then
        local risk = ENV.__AM_ANALYZER_REQUEST_RISK
        if type(risk) == "table" and risk.account == LocalPlayer.UserId
            and Runtime.playerID(select(4,getTradeSides(trade))) == risk.target then
            ENV.__AM_ANALYZER_REQUEST_RISK = nil
        end

        State.requestStarted =
            nil

        Runtime.autoControllerPhase("MANAGING TRADE")
        manageAutoTrade(
            trade
        )

        return
    end

    if State.tradeID then

        local endedPartner =
            State.partner

        cooldown(endedPartner)

        setTestStatus(
            "POST-TRADE RESCAN",
            C.YELLOW
        )

        testLog(
            "TRADE ENDED -> RESCAN INVENTORY"
        )

        -- Give ClientData a moment to receive the completed trade result.
        Runtime.task.wait(
            1.25
        )

        if select(2, getTrade()) ~= "ABSENT" then return end
        scanInventoryAndLog(
            "POST TRADE SCAN"
        )
        if select(2, getTrade()) ~= "ABSENT" then return end
        Runtime.inventorySignatureAt = nil
        resetState()

        -- Do not instantly send another request in the same cycle.
        return
    end

    local requestRisk = Runtime.requestRiskActive()
    if requestRisk then
        setTestStatus((requestRisk.sent and "REQUEST SENT • WAIT " or "REQUEST RESULT UNKNOWN • WAIT ") .. math.ceil(requestRisk.expires-os.clock()) .. "s", C.YELLOW)
        return
    end

    if
        State.target
        and State.requestStarted
    then

        if
            not State.target.Parent
        then

            resetState()

            return
        end

        local elapsed =
            os.clock()
            - State.requestStarted

        setTestStatus(
            "WAIT "
            .. State.target.Name
            .. " "
            .. math.max(
                0,
                math.ceil(
                    (State.requestUncertainUntil or (State.requestStarted + Settings.requestTimeout)) - os.clock()
                )
            )
            .. "s",
            C.YELLOW
        )

        if os.clock() >= (State.requestUncertainUntil or (State.requestStarted + Settings.requestTimeout)) then

            cooldown(
                State.target
            )

            State.target =
                nil

            State.requestStarted =
                nil
        end

        return
    end

    local preflightGeneration=AutoTradeGeneration
    if AMVGG.dataStale or not AMVGG.ready then setTestStatus("WAIT AMVGG",C.YELLOW) return end
    Runtime.autoControllerPhase("VALUING INVENTORY")
    local available=valuedInventory()
    if not Settings.autoTrade or preflightGeneration~=AutoTradeGeneration or not Runtime.alive() or select(2, getTrade()) ~= "ABSENT" then return end
    if #available==0 then
        setTestStatus("NO SAFE ITEMS • NO REQUEST",C.YELLOW)
        return
    end

    local target =
        randomPlayer()

    if not target then

        setTestStatus(
            "NO PLAYER",
            C.YELLOW
        )

        return
    end

    State.target =
        target

    State.requestStarted, State.requestUncertainUntil = nil, nil
    State.requestSendingAt = os.clock()

    setTestStatus(
        "REQUEST -> "
        .. target.Name,
        C.YELLOW
    )

    testLog(
        "REQUEST",
        target.Name
    )

    Runtime.autoControllerPhase("SENDING REQUEST")
    local sent, reason = sendTrade(target)
    if not Runtime.alive() or not Settings.autoTrade or AutoTradeGeneration ~= preflightGeneration
        or State.target ~= target then return end
    State.requestSendingAt = nil
    if getTrade() then return end
    if sent then
        State.requestStarted = os.clock()
    elseif reason == "REMOTE TIMEOUT" or reason == "REMOTE BUSY" or reason == "REQUEST RESULT PENDING"
        or (type(reason)=="string" and reason:find("REMOTE UNCERTAIN:",1,true)==1) then
        State.requestStarted = os.clock()
        State.requestUncertainUntil = os.clock() + math.max(30, Settings.requestTimeout)
        testLog("REQUEST RESULT UNKNOWN • WAIT BEFORE NEXT REQUEST")
    else
        testLog("REQUEST FAILED")
        cooldown(target)
        State.target, State.requestStarted, State.requestUncertainUntil = nil, nil, nil
    end

end


--============================================================
-- LIVE TRADE DISPLAY
--============================================================

function Runtime.manualTradeLabel(evaluation)
    local profit = num(evaluation.profit)
    if profit == nil then return "WAITING" end
    local label = math.abs(profit) <= 0.000000001 and "FAIR" or (profit > 0 and "WIN" or "LOSE")
    if profit > 0 and not evaluation.valid then label ..= " • BELOW TARGET" end
    return label
end

local function updateTradeDisplay()
    local trade, status = getTrade()
    if status == "ERROR" then
        Runtime.ui.summary(nil,nil,true)
        TradeInfo.Text=""
        TradeStatus.Text, TradeStatus.TextColor3 = "TRADE READ ERROR • WAITING", C.YELLOW
        return
    end
    if not trade then
        local storage = Runtime.storageNotice()
        TradeStatus.Text, TradeStatus.TextColor3, TradeInfo.Text = storage and "STORAGE ERROR" or "WAITING FOR TRADE", storage and C.YELLOW or C.MUTED, storage or ""
        Runtime.ui.summary(nil,nil,storage)
        return
    end
    local myOffer, theirOffer, _, partner = getTradeSides(trade)
    if not myOffer or not theirOffer then
        Runtime.ui.summary(nil,nil,true)
        TradeInfo.Text=""
        TradeStatus.Text,TradeStatus.TextColor3="WAITING FOR BOTH OFFERS",C.YELLOW
        return
    end
    local evaluation = evaluateTrade(myOffer, theirOffer)
    local mine, theirs = evaluation.mine, evaluation.theirs
    Runtime.ui.summary(evaluation,partner)
    local lines = {"PARTNER: " .. playerName(partner)}
    local storage = Runtime.storageNotice()
    if storage then lines[#lines + 1] = storage end
    if AMVGG.dataStale then
        lines[#lines + 1] = "LAST GOOD PRICES • UPDATE FAILED • AUTO ACCEPT BLOCKED"
    end
    local function side(title, result, incoming)
        lines[#lines + 1] = ""
        lines[#lines + 1] = "========== " .. title .. " =========="
        for index, row in ipairs(result.items) do
            local data, notes = row.data, {}
            local excludedIncoming=incoming and row.ignoredIncomingUnwanted and Runtime.isExcludedTradeItem(row.raw)
            local value = excludedIncoming and "0" or (data.known and valueText(data.value) or "UNKNOWN")
            if not data.known and not excludedIncoming then
                local raw = type(row.raw) == "table" and row.raw or {}
                notes[#notes + 1] = tostring(data.reason or "UNKNOWN")
                    .. " • " .. tostring(raw.category or "NO CATEGORY") .. "/" .. tostring(raw.kind or "NO ID")
            end
            if data.estimated and not excludedIncoming then value = "~" .. value end
            if data.newIgnored then notes[#notes + 1] = "NEW ITEM • NOT COUNTED" end
            if row.ignoredByMin then notes[#notes + 1] = "BELOW MIN • NOT COUNTED" end
            if row.ignoredIncomingUnwanted then
                notes[#notes + 1] = tostring(row.ignoredIncomingReason) .. " • NOT COUNTED"
            end
            local analysis = data.analysis
            if incoming and row.minimumWinPercent and row.effectiveValue > 0 then
                notes[#notes + 1] = "MIN WIN " .. tostring(row.minimumWinPercent) .. "%"
            end
            if incoming and analysis and analysis.isRealPet then
                notes[#notes + 1] = analysis.demandStars and ("Demand " .. tostring(analysis.demandStars)) or "DEMAND UNKNOWN"
            end
            lines[#lines + 1] = tostring(index) .. ". " .. data.name .. " " .. getVariant(row.raw)
                .. " = " .. value .. (#notes > 0 and (" [" .. table.concat(notes, " | ") .. "]") or "")
        end
        lines[#lines + 1] = title .. " COUNTED TOTAL = " .. valueText(result.total)
    end
    side("YOU", mine, false)
    side("THEM", theirs, true)
    if Settings.autoTrade then
        lines[#lines + 1] = evaluation.ownThreeStar
            and "POLICY: OUR 3 STAR PET | THEIR 3/2/1 STAR: 15/20/25%; ITEMS: 20%; TOLERANCE: 0.15pp"
            or "POLICY: STANDARD DEMAND"
        lines[#lines + 1] = "THEM DEMAND CREDIT = " .. valueText(theirs.effectiveTotal)
    end
    TradeInfo.Text = table.concat(lines, "\n")
    if evaluation.blocked then
        TradeStatus.Text, TradeStatus.TextColor3 = "BLOCK • " .. tostring(evaluation.reason), C.RED
    elseif not evaluation.profit then
        TradeStatus.Text, TradeStatus.TextColor3 = "WAITING", C.YELLOW
    else
        local label = Settings.autoTrade and (evaluation.valid and "AUTO: VALUE CHECK PASSED" or "AUTO: NEED ADD")
            or Runtime.manualTradeLabel(evaluation)
        TradeStatus.Text = string.format("%s • COUNTED PROFIT %+.2f%%", label, evaluation.profit)
        TradeStatus.TextColor3 = evaluation.valid and C.GREEN or C.YELLOW
    end
end


--============================================================
-- REMOTE STATUS LOG
--============================================================

testLog(
    "REQUEST",
    TradeRemote.SendRequest
        and "OK"
        or "MISS",
    TradeRemote.SendRequestName
        or ""
)


testLog(
    "ADD",
    TradeRemote.Add
        and "OK"
        or "MISS",
    TradeRemote.AddName
        or ""
)


testLog(
    "REMOVE",
    TradeRemote.Remove
        and "OK"
        or "MISS",
    TradeRemote.RemoveName
        or ""
)


testLog(
    "ACCEPT",
    TradeRemote.Accept
        and "OK"
        or "MISS"
)


testLog(
    "UNACCEPT",
    TradeRemote.Unaccept
        and "OK"
        or "MISS"
)


testLog(
    "CONFIRM",
    TradeRemote.Confirm
        and "OK"
        or "MISS"
)


testLog(
    "DECLINE",
    TradeRemote.Decline
        and "OK"
        or "MISS"
)


testLog(
    "SUGGEST ITEM",
    TradeRemote.SuggestItem
        and "READY / INVENTORY SUGGEST"
        or "MISS"
)


--============================================================
-- CLOSE / OPEN
--============================================================

local OpenButton =
    button(
        Gui,
        "AM",

        UDim2.fromOffset(
            48,
            48
        ),

        UDim2.fromOffset(
            12,
            12
        )
    )


OpenButton.Visible =
    false

OpenButton.BackgroundColor3 =
    C.ACCENT

OpenButton.TextColor3=C.BG
OpenButton.TextSize=15
Runtime.connect(CloseButton.Activated,function()
    Main.Visible=false
    OpenButton.Visible=true
    OpenButton.Position=UDim2.fromOffset(12,20)
    Runtime.ui.ease(OpenButton,{Position=UDim2.fromOffset(12,12)})
end)
Runtime.connect(OpenButton.Activated,function()
    OpenButton.Visible=false
    Main.Visible=true
    local page=Pages[Runtime.ui.current]
    if page then
        page.Position=UDim2.fromOffset(0,10)
        Runtime.ui.ease(page,{Position=UDim2.fromOffset(0,0)})
    end
end)

--============================================================
-- AMVGG INITIAL LOAD
--============================================================

setBoot(
    "4/9",
    "AMVGG LOAD"
)


Runtime.task.spawn(
    function()

        local ok,
            err =
            pcall(
                function()

                    refresh()

                    Runtime.requestHistoryUpdate()

                    Runtime.updateStatusPage()

                    Runtime.rebuildSearch()
                end
            )

        if not ok then

            AMVGG.error =
                tostring(
                    err
                )

            warn(
                "[AMVGG ERROR]",
                err
            )
        end
    end
)


--============================================================
-- TRADE DISPLAY LOOP
--============================================================

setBoot(
    "5/9",
    "TRADE LOOP"
)


Runtime.task.spawn(
    function()

        while Gui.Parent do

            local ok,
                err =
                pcall(
                    updateTradeDisplay
                )

            if not ok then

                warn(
                    "[TRADE DISPLAY ERROR]",
                    err
                )
            end

            Runtime.task.wait(
                0.6
            )
        end
    end
)


--============================================================
-- AUTO TRADE LOOP
--============================================================

Runtime.task.spawn(function()
    while Runtime.alive() and Gui.Parent do
        if os.clock()>=(Runtime.deviceSyncAt or 0) then Runtime.syncDeviceSettings() end
        Runtime.task.wait(1)
    end
end)

-- One controller at a time. A suspended operation is never replaced with a
-- second sender. A loader-owned supervisor replaces only an ended thread.
function Runtime.autoControllerCurrent(state)
    return Runtime.alive() and not Runtime.guiClosed and Runtime.autoController == state
end

function Runtime.autoControllerPhase(phase)
    local state = Runtime.autoController
    if state and state.phase ~= phase then
        state.phase, state.phaseSince = phase, os.clock()
    end
end

function Runtime.autoControllerTrace(reason)
    local message = tostring(reason)
    if debug and type(debug.traceback)=="function" then
        local ok, trace = pcall(debug.traceback, message, 2)
        if ok and type(trace)=="string" then return trace:sub(1,2000) end
    end
    return message
end

function Runtime.autoControllerFailure(state, reason)
    local trace, now = tostring(reason), os.clock()
    local message = (trace:match("[^\r\n]+") or trace):sub(1,260)
    local lowered = message:lower()
    if Runtime.isPermissionError(message) then
        Runtime.permissionFailure=Runtime.permissionFailure or message
        Runtime.cancelAcceptanceOnPermission()
        state.blocked = "CLIENT PERMISSION"
    end
    state.error, state.trace = message, trace:sub(1,2000)
    Runtime.autoControllerLastError, Runtime.autoControllerLastTrace = state.error, state.trace
    local previous = Runtime.autoControllerErrorLog
    if not previous or previous.message~=message or now-previous.at>=10 then
        Runtime.autoControllerErrorLog = {message=message,at=now}
        pcall(testLog, "AUTO CONTROLLER ERROR", message)
    end
    local checked, current = pcall(Runtime.autoControllerCurrent, state)
    if checked and current then
        pcall(setTestStatus, state.blocked and "AUTO BLOCKED • CLIENT PERMISSION"
            or "AUTO ERROR • RETRY: " .. message:sub(1,100), C.RED)
    end
end

function Runtime.autoControllerStep()
    if Runtime.permissionFailure then return end
    Runtime.autoControllerPhase("CHECKING TRADE")
    if Settings.autoTrade and Settings.plazaAutoRoute
        and not getTrade()
        and not (State.target and State.requestStarted)
        and (not PlazaRouter.readyForTrading or PlazaRouter.preparing or PlazaRouter.teleporting) then
        setTestStatus(PlazaRouter.teleporting and "TELEPORTING TO TRADING PLAZA"
            or "PLAZA ROUTER • DETECTING SERVER", C.YELLOW)
    elseif Settings.autoTrade then
        runAutoTrade()
    else
        Runtime.finishStopAcceptance()
        InventoryFlow.stop("Auto Trade disabled")
        setTestStatus("OFF", C.MUTED)
    end
end

function Runtime.autoControllerRestartReady(state)
    -- A cancelled parent may still own a bounded storage/catalog worker.
    -- Keep references until every child has actually stopped.
    if not state.cleanupThreads then
        state.cleanupThreads = {}
        local function collect(parent)
            for child in pairs((Runtime.boundedChildren or {})[parent] or {}) do
                if not state.cleanupThreads[child] then
                    state.cleanupThreads[child] = true
                    collect(child)
                end
            end
        end
        if state.thread then collect(state.thread) end
    end
    for child in pairs(state.cleanupThreads) do
        if coroutine.status(child) ~= "dead" then
            Runtime.atomicCheck(function() Runtime.cancelBounded(child) return true end)
            if coroutine.status(child) ~= "dead" then return false end
        end
    end
    -- Native RPC children are independently registered. Preserve their normal
    -- uncertainty window before retiring an orphan; never start another sender
    -- while the old worker can still dispatch.
    for _, operation in pairs(Runtime.remoteCalls or {}) do
        if not operation.done then
            if os.clock() < (operation.expires or math.huge) then return false end
            if type(operation.thread) ~= "thread" then return false end
            operation.abandoned, operation.uncertain = true, true
            Runtime.atomicCheck(function() Runtime.cancelBounded(operation.thread) return true end)
            if coroutine.status(operation.thread) ~= "dead" then return false end
            operation.done, operation.result = true, nil
        end
    end
    return true
end

function Runtime.ensureAutoController()
    if not Runtime.alive() or Runtime.guiClosed then return false end
    local state, now = Runtime.autoController, os.clock()
    if Runtime.permissionFailure then
        if not state then
            state={phase="BLOCKED",ticks=0,restarts=0}
            Runtime.autoController=state
        end
        state.blocked="CLIENT PERMISSION"
    end
    if state and state.blocked then
        Runtime.cancelAcceptanceOnPermission()
        pcall(setTestStatus, Settings.autoTrade and "AUTO BLOCKED • CLIENT PERMISSION" or "OFF", C.RED)
        return false
    end
    if state and type(state.thread) == "thread" and coroutine.status(state.thread) ~= "dead" then
        if Settings.autoTrade and state.phase ~= "SLEEP"
            and now - (state.phaseSince or now) >= 15 then
            pcall(setTestStatus, "AUTO WAIT • " .. tostring(state.phase) .. " • "
                .. math.floor(now - state.phaseSince) .. "s", C.YELLOW)
        end
        return false
    end
    if state and not Runtime.autoControllerRestartReady(state) then
        if Settings.autoTrade then
            pcall(setTestStatus, "AUTO RECOVERY • WAITING FOR PREVIOUS OPERATION", C.YELLOW)
        end
        return false
    end
    if now < (Runtime.autoControllerNextStart or 0) then return false end
    Runtime.autoControllerNextStart = now + 1
    local restarts = state and (state.restarts or 0) + 1 or 0
    if state then
        pcall(testLog, "AUTO CONTROLLER RESTART", restarts, state.error or "WORKER ENDED")
    end
    state = {phase="STARTING", phaseSince=now, startedAt=now, restarts=restarts, ticks=0}
    Runtime.autoController = state
    if Settings.autoTrade then
        pcall(setTestStatus, restarts > 0 and "AUTO RESTARTING" or "AUTO STARTING", C.YELLOW)
    else
        pcall(setTestStatus, "OFF", C.MUTED)
    end
    state.thread = Runtime.task.spawn(function()
        local ok, err = xpcall(function()
            while Runtime.autoControllerCurrent(state) do
                state.lastTick, state.ticks = os.clock(), state.ticks + 1
                Runtime.autoControllerPhase("CHECKING TRADE")
                local stepped, why = xpcall(Runtime.autoControllerStep, Runtime.autoControllerTrace)
                if not stepped then Runtime.autoControllerFailure(state, why) end
                if state.blocked then return end
                if not Runtime.autoControllerCurrent(state) then return end
                Runtime.autoControllerPhase("SLEEP")
                Runtime.task.wait(.42)
                if stepped and state.ticks>=10 then Runtime.autoControllerFatalFailures=0 end
            end
        end, Runtime.autoControllerTrace)
        if not ok then
            Runtime.autoControllerFatalFailures = (Runtime.autoControllerFatalFailures or 0)+1
            local delay = math.min(30,2^math.min(5,Runtime.autoControllerFatalFailures-1))
            Runtime.autoControllerNextStart = math.max(Runtime.autoControllerNextStart or 0,os.clock()+delay)
            Runtime.autoControllerFailure(state, err)
        end
        state.endedAt = os.clock()
    end)
    return true
end

setBoot("6/9", "AUTO LOOP")
Runtime.ensureAutoController()
-- Start from the same loader context as the ordinary display/storage jobs.
-- No engine event callback is responsible for creating trading workers.
Runtime.autoControllerSupervisor = Runtime.task.spawn(function()
    while Runtime.alive() and not Runtime.guiClosed do
        local ok, err = xpcall(Runtime.ensureAutoController, Runtime.autoControllerTrace)
        if not ok then
            local state=Runtime.autoController
            if state then Runtime.autoControllerFailure(state, err) end
        end
        Runtime.task.wait(1)
    end
end)


--============================================================
-- LOG LOOP
--============================================================

setBoot(
    "7/9",
    "LOG LOOP"
)


Runtime.task.spawn(
    function()

        while Gui.Parent do

            local text=table.concat(TestLogs,"\n")
            if LogBox.Text~=text then LogBox.Text=text end

            Runtime.updateStatusPage()

            Runtime.task.wait(
                0.8
            )
        end
    end
)


--============================================================
-- PERIODIC AMVGG REFRESH
--============================================================

function Runtime.waitForPriceRefresh()
    local fallback = os.clock()
    while Runtime.alive() and Gui.Parent do
        local now = os.clock()
        if AMVGG.loading then
            if now - (Runtime.priceRefreshStarted or fallback) >= 125 then return true end
            Runtime.task.wait(1)
        else
            local due=Runtime.nextPriceRefreshAt()
            local remaining = due - now
            if remaining <= 0 then return true end
            Runtime.task.wait(math.min(1, remaining))
        end
    end
    return false
end

Runtime.task.spawn(function()
    while Runtime.alive() and Gui.Parent and Runtime.waitForPriceRefresh() do
        local ok, err = pcall(function()
            testLog("AMVGG REFRESH")
            local refreshed = refresh(true)
            Runtime.requestHistoryUpdate()
            Runtime.rebuildSearch()
            return refreshed
        end)
        if not ok then
            Runtime.priceCycleRetryAt=os.clock()+30
            testLog("REFRESH ERROR",err)
        else Runtime.priceCycleRetryAt=nil end
    end
end)


--============================================================


-- PLAYER CLEANUP
--============================================================

Runtime.connect(Players.PlayerRemoving,
    function(player)

        local expires=PlayerCooldowns[player.UserId]
        if expires and os.clock()>=expires then PlayerCooldowns[player.UserId]=nil end

        if
            State.target
            == player
        then

            State.target =
                nil

            State.requestStarted =
                nil
        end
    end
)


--============================================================
-- READY
--============================================================

setBoot(
    "8/9",
    "FINALIZING"
)


setPage(
    "TRADE"
)


saveSettings("boot")


setBoot(
    "9/9",
    "READY"
)


print(
    "[AM V"
    .. VERSION
    .. "] READY"
)


Runtime.task.delay(
    2.5,
    function()

        if
            BootGui
            and BootGui.Parent
        then

            BootGui:Destroy()
        end
    end
)
Runtime.bootStatus = "READY"
Runtime.initializingThread = nil

]====]
local amEnv = type(getgenv) == "function" and getgenv() or _G
amEnv.__AM_ANALYZER_RESTART_SOURCE = amSource
local amRun, amError = loadstring(amSource)
if not amRun then error("AM compile: " .. tostring(amError)) end
return amRun()
