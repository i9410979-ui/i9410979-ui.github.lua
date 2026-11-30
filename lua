--[[
    VoidPulse — Client-side Utility (Xeno-optimized build)

    Что изменено против исходника:
      * радар считается 20 раз/с (было 60), без GetPlayers() и sqrt в кадре,
        исправлено зеркальное отображение (right = look x up);
      * ауры: 20 сегментов halo вместо 32, 8 вместо 10 на кольцо спирали,
        кэш math/Vector3/CFrame локально -> меньше записей CFrame и аллокаций;
      * noclip: список частей кэшируется, GetChildren() не вызывается каждый кадр,
        при выключении коллизии восстанавливаются;
      * saveSettings: запись файла с дебаунсом 0.5 с (writefile не в кадре);
      * орбита: один флаг состояния, центр фиксируется один раз,
        кнопки больше не рассинхронизируются со state;
      * атмосфера: один объект вместо двух, Environment* восстанавливаются;
      * Speed Hack (WalkSpeed) и FOV + «растяжение» (FOV x1.35), с сохранением в файл;
      * вкладки: Sky & Time + Sky Color -> ESP & Auras; speed / fov / noclip /
        anti-afk / TP / orbit -> Utilities; точки внизу подсвечивают активную;
      * getgenv-гард, conn-трекинг и destroyAll: повторный запуск/Reset не
        оставляет висящих коннектов, Highlight'ов и изменённого Lighting.

    Настройки: UtilitySettings.json (в Xeno — %LOCALAPPDATA%\Xeno\workspace)
    Клавиши: K — меню, O — орбита.
]]

-- ================== XENO BOOTSTRAP ==================
local GENV = getgenv and getgenv() or _G
if GENV.VoidPulse and type(GENV.VoidPulse.destroy) == "function" then
    pcall(GENV.VoidPulse.destroy)
end

local conns = {}
local function conn(c)
    conns[#conns + 1] = c
    return c
end

local destroyAll -- forward declaration (определяется в конце)

-- ================== SERVICES ==================
local Players         = game:GetService("Players")
local RunService      = game:GetService("RunService")
local UIS             = game:GetService("UserInputService")
local TeleportService = game:GetService("TeleportService")
local HttpService     = game:GetService("HttpService")
local Lighting        = game:GetService("Lighting")
local VirtualUser     = game:GetService("VirtualUser")
local LocalPlayer     = Players.LocalPlayer

local playerGui = LocalPlayer:WaitForChild("PlayerGui")

-- если осталось меню от старой версии скрипта — убрать, чтобы не было двух окон
local staleGui = playerGui:FindFirstChild("UtilityGui")
if staleGui then
    pcall(function() staleGui:Destroy() end)
    print("[VoidPulse] старое меню UtilityGui удалено")
end
print("[VoidPulse] build 2 загружается (speed + fov/stretch + новые вкладки)")

-- ================== SETTINGS ==================
local SETTINGS_FILE = "UtilitySettings.json"

local defaultState = {
    espEnabled      = false,
    espOutline      = Color3.fromRGB(0, 255, 120),
    espFill         = Color3.fromRGB(0, 255, 120),
    espOutlineAlpha = 0,
    espFillAlpha    = 0.7,

    haloEnabled     = false,
    haloColor       = Color3.fromRGB(255, 215, 0),

    spiralEnabled   = false,
    spiralColor     = Color3.fromRGB(0, 200, 255),

    sticksEnabled   = false,
    sticksColor     = Color3.fromRGB(255, 140, 0),

    hSticksEnabled  = false,
    hSticksColor    = Color3.fromRGB(255, 50, 150),

    noclip          = false,
    antiAfk         = false,
    grayFogEnabled  = false,

    speedEnabled    = false,
    speedValue      = 40,

    fovEnabled      = false,
    fovValue        = 70,
    stretchEnabled  = false,

    pulseEnabled    = false,
    pulseColor      = Color3.fromRGB(120, 90, 255),
    pulseAlpha      = 80,
    pulseSpeed      = 60,
    pulseSize       = 10,
    pulseCount      = 3,
    pulseFlat       = false,

    fxBloom         = false,
    fxCC            = false,
    fxSunRays       = false,
    snowEnabled     = false,

    atmoDensity     = 25,
    atmoHaze        = 15,
    atmoOffset      = 10,
    atmoGlare       = 20,

    uiOpacity       = 92,
    uiCorner        = 12,
    uiGlow          = false,
    uiGradient      = false,
    uiHover         = true,

    orbitEnabled    = false,
    orbitSpeed      = 3.5,
    orbitRadius     = 6,
    orbitTarget     = "",

    uiPlayersOpen   = true,
    uiOrbitOpen     = true,

    radarEnabled    = true,
    radarVisible    = true,

    skyMode         = "Default",
    skyColor        = Color3.fromRGB(128, 128, 128),

    uiBgColor       = Color3.fromRGB(18, 18, 24),
    uiHeaderColor   = Color3.fromRGB(25, 25, 35),
    uiAccentColor   = Color3.fromRGB(0, 255, 120),
    uiButtonColor   = Color3.fromRGB(32, 32, 42),
    uiTextColor     = Color3.fromRGB(220, 220, 220)
}

local state = {}

local function colorToTable(c) return { R = c.R, G = c.G, B = c.B } end
local function tableToColor(t)
    if type(t) == "table" and t.R and t.G and t.B then return Color3.new(t.R, t.G, t.B) end
    return Color3.new(1, 1, 1)
end

local savePending = false

local function saveSettingsNow()
    local dataToSave = {
        espEnabled = state.espEnabled, espOutline = colorToTable(state.espOutline),
        espFill = colorToTable(state.espFill), espOutlineAlpha = state.espOutlineAlpha,
        espFillAlpha = state.espFillAlpha, haloEnabled = state.haloEnabled,
        haloColor = colorToTable(state.haloColor), spiralEnabled = state.spiralEnabled,
        spiralColor = colorToTable(state.spiralColor), sticksEnabled = state.sticksEnabled,
        sticksColor = colorToTable(state.sticksColor), hSticksEnabled = state.hSticksEnabled,
        hSticksColor = colorToTable(state.hSticksColor),
        noclip = state.noclip, antiAfk = state.antiAfk,
        grayFogEnabled = state.grayFogEnabled,
        speedEnabled = state.speedEnabled, speedValue = state.speedValue,
        fovEnabled = state.fovEnabled, fovValue = state.fovValue,
        stretchEnabled = state.stretchEnabled,
        pulseEnabled = state.pulseEnabled, pulseColor = colorToTable(state.pulseColor),
        pulseAlpha = state.pulseAlpha, pulseSpeed = state.pulseSpeed,
        pulseSize = state.pulseSize, pulseCount = state.pulseCount, pulseFlat = state.pulseFlat,
        fxBloom = state.fxBloom, fxCC = state.fxCC, fxSunRays = state.fxSunRays,
        snowEnabled = state.snowEnabled,
        atmoDensity = state.atmoDensity, atmoHaze = state.atmoHaze,
        atmoOffset = state.atmoOffset, atmoGlare = state.atmoGlare,
        uiOpacity = state.uiOpacity, uiCorner = state.uiCorner,
        uiGlow = state.uiGlow, uiGradient = state.uiGradient, uiHover = state.uiHover,
        orbitEnabled = state.orbitEnabled, orbitSpeed = state.orbitSpeed,
        orbitRadius = state.orbitRadius, orbitTarget = state.orbitTarget,
        uiPlayersOpen = state.uiPlayersOpen, uiOrbitOpen = state.uiOrbitOpen,
        radarEnabled = state.radarEnabled, radarVisible = state.radarVisible,
        skyMode = state.skyMode, skyColor = colorToTable(state.skyColor),
        uiBgColor = colorToTable(state.uiBgColor), uiHeaderColor = colorToTable(state.uiHeaderColor),
        uiAccentColor = colorToTable(state.uiAccentColor), uiButtonColor = colorToTable(state.uiButtonColor),
        uiTextColor = colorToTable(state.uiTextColor)
    }
    local ok, err = pcall(function()
        writefile(SETTINGS_FILE, HttpService:JSONEncode(dataToSave))
    end)
    if not ok then warn("[VoidPulse] save failed:", err) end
end

-- дебаунс: writefile синхронный, поэтому пишем один раз на пачку изменений
local function saveSettings()
    if savePending then return end
    savePending = true
    task.delay(0.5, function()
        savePending = false
        saveSettingsNow()
    end)
end

local function loadSettings()
    local loaded = {}
    local success, content = pcall(function()
        if isfile and isfile(SETTINGS_FILE) then return readfile(SETTINGS_FILE) end
        return nil
    end)
    if success and content then
        local decodeSuccess, decoded = pcall(function() return HttpService:JSONDecode(content) end)
        if decodeSuccess and type(decoded) == "table" then loaded = decoded end
    end
    state.espEnabled = loaded.espEnabled or defaultState.espEnabled
    state.espOutline = loaded.espOutline and tableToColor(loaded.espOutline) or defaultState.espOutline
    state.espFill = loaded.espFill and tableToColor(loaded.espFill) or defaultState.espFill
    state.espOutlineAlpha = loaded.espOutlineAlpha or defaultState.espOutlineAlpha
    state.espFillAlpha = loaded.espFillAlpha or defaultState.espFillAlpha
    state.haloEnabled = loaded.haloEnabled or defaultState.haloEnabled
    state.haloColor = loaded.haloColor and tableToColor(loaded.haloColor) or defaultState.haloColor
    state.spiralEnabled = loaded.spiralEnabled or defaultState.spiralEnabled
    state.spiralColor = loaded.spiralColor and tableToColor(loaded.spiralColor) or defaultState.spiralColor
    state.sticksEnabled = loaded.sticksEnabled or defaultState.sticksEnabled
    state.sticksColor = loaded.sticksColor and tableToColor(loaded.sticksColor) or defaultState.sticksColor
    state.hSticksEnabled = loaded.hSticksEnabled or defaultState.hSticksEnabled
    state.hSticksColor = loaded.hSticksColor and tableToColor(loaded.hSticksColor) or defaultState.hSticksColor
    state.noclip = loaded.noclip or defaultState.noclip
    state.antiAfk = loaded.antiAfk or defaultState.antiAfk
    state.grayFogEnabled = loaded.grayFogEnabled or defaultState.grayFogEnabled
    if loaded.speedEnabled ~= nil then state.speedEnabled = loaded.speedEnabled else state.speedEnabled = defaultState.speedEnabled end
    state.speedValue = tonumber(loaded.speedValue) or defaultState.speedValue
    if loaded.fovEnabled ~= nil then state.fovEnabled = loaded.fovEnabled else state.fovEnabled = defaultState.fovEnabled end
    state.fovValue = tonumber(loaded.fovValue) or defaultState.fovValue
    if loaded.stretchEnabled ~= nil then state.stretchEnabled = loaded.stretchEnabled else state.stretchEnabled = defaultState.stretchEnabled end
    if loaded.pulseEnabled ~= nil then state.pulseEnabled = loaded.pulseEnabled else state.pulseEnabled = defaultState.pulseEnabled end
    state.pulseColor = loaded.pulseColor and tableToColor(loaded.pulseColor) or defaultState.pulseColor
    state.pulseAlpha = tonumber(loaded.pulseAlpha) or defaultState.pulseAlpha
    state.pulseSpeed = tonumber(loaded.pulseSpeed) or defaultState.pulseSpeed
    state.pulseSize = tonumber(loaded.pulseSize) or defaultState.pulseSize
    state.pulseCount = tonumber(loaded.pulseCount) or defaultState.pulseCount
    if loaded.pulseFlat ~= nil then state.pulseFlat = loaded.pulseFlat else state.pulseFlat = defaultState.pulseFlat end
    if loaded.fxBloom ~= nil then state.fxBloom = loaded.fxBloom else state.fxBloom = defaultState.fxBloom end
    if loaded.fxCC ~= nil then state.fxCC = loaded.fxCC else state.fxCC = defaultState.fxCC end
    if loaded.fxSunRays ~= nil then state.fxSunRays = loaded.fxSunRays else state.fxSunRays = defaultState.fxSunRays end
    if loaded.snowEnabled ~= nil then state.snowEnabled = loaded.snowEnabled else state.snowEnabled = defaultState.snowEnabled end
    state.atmoDensity = tonumber(loaded.atmoDensity) or defaultState.atmoDensity
    state.atmoHaze = tonumber(loaded.atmoHaze) or defaultState.atmoHaze
    state.atmoOffset = tonumber(loaded.atmoOffset) or defaultState.atmoOffset
    state.atmoGlare = tonumber(loaded.atmoGlare) or defaultState.atmoGlare
    state.uiOpacity = tonumber(loaded.uiOpacity) or defaultState.uiOpacity
    state.uiCorner = tonumber(loaded.uiCorner) or defaultState.uiCorner
    if loaded.uiGlow ~= nil then state.uiGlow = loaded.uiGlow else state.uiGlow = defaultState.uiGlow end
    if loaded.uiGradient ~= nil then state.uiGradient = loaded.uiGradient else state.uiGradient = defaultState.uiGradient end
    if loaded.uiHover ~= nil then state.uiHover = loaded.uiHover else state.uiHover = defaultState.uiHover end
    state.orbitEnabled = loaded.orbitEnabled or defaultState.orbitEnabled
    state.orbitSpeed = loaded.orbitSpeed or defaultState.orbitSpeed
    state.orbitRadius = loaded.orbitRadius or defaultState.orbitRadius
    state.orbitTarget = loaded.orbitTarget or defaultState.orbitTarget
    if loaded.uiPlayersOpen ~= nil then state.uiPlayersOpen = loaded.uiPlayersOpen else state.uiPlayersOpen = defaultState.uiPlayersOpen end
    if loaded.uiOrbitOpen ~= nil then state.uiOrbitOpen = loaded.uiOrbitOpen else state.uiOrbitOpen = defaultState.uiOrbitOpen end
    if loaded.radarEnabled ~= nil then state.radarEnabled = loaded.radarEnabled else state.radarEnabled = defaultState.radarEnabled end
    if loaded.radarVisible ~= nil then state.radarVisible = loaded.radarVisible else state.radarVisible = defaultState.radarVisible end
    state.skyMode = loaded.skyMode or defaultState.skyMode
    state.skyColor = loaded.skyColor and tableToColor(loaded.skyColor) or defaultState.skyColor
    state.uiBgColor = loaded.uiBgColor and tableToColor(loaded.uiBgColor) or defaultState.uiBgColor
    state.uiHeaderColor = loaded.uiHeaderColor and tableToColor(loaded.uiHeaderColor) or defaultState.uiHeaderColor
    state.uiAccentColor = loaded.uiAccentColor and tableToColor(loaded.uiAccentColor) or defaultState.uiAccentColor
    state.uiButtonColor = loaded.uiButtonColor and tableToColor(loaded.uiButtonColor) or defaultState.uiButtonColor
    state.uiTextColor = loaded.uiTextColor and tableToColor(loaded.uiTextColor) or defaultState.uiTextColor
end
loadSettings()

-- ================== HELPERS ==================
local palette = {
    Color3.fromRGB(255, 60, 60), Color3.fromRGB(60, 255, 100),
    Color3.fromRGB(60, 140, 255), Color3.fromRGB(255, 220, 60),
    Color3.fromRGB(60, 240, 240), Color3.fromRGB(255, 80, 220),
    Color3.fromRGB(255, 255, 255), Color3.fromRGB(255, 150, 40),
    Color3.fromRGB(18, 18, 24), Color3.fromRGB(0, 0, 0)
}

-- локальные ссылки на частые функции: в Luau это меньше hash-lookup в горячих циклах
local sin, cos, sqrt, pi = math.sin, math.cos, math.sqrt, math.pi
local v3, cfNew, cfLook = Vector3.new, CFrame.new, CFrame.lookAt
local mclamp = math.clamp

local function safe(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then warn("[Utility]", err) end
    return ok
end

local function corner(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 6)
    c.Parent = parent
    return c
end

-- ================== GUI ==================
local gui = Instance.new("ScreenGui")
gui.Name = "UtilityGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 10
gui.Parent = playerGui

local main = Instance.new("Frame")
main.Size = UDim2.new(0, 1020, 0, 560)
main.Position = UDim2.new(0, 30, 0.5, -270)
main.BackgroundColor3 = state.uiBgColor
main.BorderSizePixel = 0
main.Visible = false
main.Active = true
main.Parent = gui
local mainCorner = corner(main, 12)

local stroke = Instance.new("UIStroke")
stroke.Color = state.uiAccentColor
stroke.Thickness = 1.5
stroke.Transparency = 0.5
stroke.Parent = main

local header = Instance.new("Frame")
header.Size = UDim2.new(1, 0, 0, 36)
header.BackgroundColor3 = state.uiHeaderColor
header.BorderSizePixel = 0
header.ZIndex = 2
header.ClipsDescendants = true
header.Parent = main
local headerCorner = corner(header, 12)

local headerGradient = Instance.new("UIGradient")
headerGradient.Color = ColorSequence.new(state.uiAccentColor:Lerp(state.uiHeaderColor, 0.3), state.uiHeaderColor)
headerGradient.Rotation = 0
headerGradient.Enabled = false
headerGradient.Parent = header

local headerAccent = Instance.new("Frame")
headerAccent.Size = UDim2.new(0, 4, 0, 18)
headerAccent.Position = UDim2.new(0, 8, 0.5, -9)
headerAccent.BackgroundColor3 = state.uiAccentColor
headerAccent.BorderSizePixel = 0
headerAccent.ZIndex = 3
headerAccent.Parent = header
corner(headerAccent, 2)

local headerLabel = Instance.new("TextLabel")
headerLabel.Size = UDim2.new(1, -150, 1, 0)
headerLabel.Position = UDim2.new(0, 18, 0, 0)
headerLabel.BackgroundTransparency = 1
headerLabel.Text = "VoidPulse v2"
headerLabel.TextColor3 = state.uiAccentColor
headerLabel.Font = Enum.Font.GothamBold
headerLabel.TextSize = 16
headerLabel.TextXAlignment = Enum.TextXAlignment.Left
headerLabel.ZIndex = 3
headerLabel.Parent = header

local headerVersion = Instance.new("TextLabel")
headerVersion.Size = UDim2.new(0, 70, 1, 0)
headerVersion.Position = UDim2.new(1, -100, 0, 0)
headerVersion.BackgroundTransparency = 1
headerVersion.Text = "build 2"
headerVersion.TextColor3 = Color3.fromRGB(140, 140, 150)
headerVersion.Font = Enum.Font.Gotham
headerVersion.TextSize = 11
headerVersion.TextXAlignment = Enum.TextXAlignment.Right
headerVersion.ZIndex = 3
headerVersion.Parent = header

local headerClose = Instance.new("TextButton")
headerClose.Size = UDim2.new(0, 26, 0, 26)
headerClose.Position = UDim2.new(1, -34, 0.5, -13)
headerClose.BackgroundColor3 = state.uiButtonColor
headerClose.BorderSizePixel = 0
headerClose.Text = "×"
headerClose.TextColor3 = state.uiTextColor
headerClose.Font = Enum.Font.GothamBold
headerClose.TextSize = 18
headerClose.ZIndex = 3
headerClose.Parent = header
corner(headerClose, 6)
headerClose.MouseButton1Click:Connect(function()
    main.Visible = false
end)

-- ================== TAB SWITCHER ==================
local tabSwitcher = Instance.new("Frame")
tabSwitcher.Size = UDim2.new(1, -20, 0, 40)
tabSwitcher.Position = UDim2.new(0, 10, 0, 48)
tabSwitcher.BackgroundTransparency = 1
tabSwitcher.Parent = main

local leftBtn = Instance.new("TextButton")
leftBtn.Size = UDim2.new(0, 42, 1, 0)
leftBtn.BackgroundColor3 = state.uiButtonColor
leftBtn.Text = "<"
leftBtn.TextColor3 = state.uiTextColor
leftBtn.Font = Enum.Font.GothamBold
leftBtn.TextSize = 20
leftBtn.Parent = tabSwitcher
corner(leftBtn, 8)

local rightBtn = Instance.new("TextButton")
rightBtn.Size = UDim2.new(0, 42, 1, 0)
rightBtn.Position = UDim2.new(1, -42, 0, 0)
rightBtn.BackgroundColor3 = state.uiButtonColor
rightBtn.Text = ">"
rightBtn.TextColor3 = state.uiTextColor
rightBtn.Font = Enum.Font.GothamBold
rightBtn.TextSize = 20
rightBtn.Parent = tabSwitcher
corner(rightBtn, 8)

local tabTitle = Instance.new("TextLabel")
tabTitle.Size = UDim2.new(1, -100, 1, 0)
tabTitle.Position = UDim2.new(0, 46, 0, 0)
tabTitle.BackgroundTransparency = 1
tabTitle.Text = "MAIN"
tabTitle.TextColor3 = state.uiTextColor
tabTitle.Font = Enum.Font.GothamBold
tabTitle.TextSize = 18
tabTitle.Parent = tabSwitcher

-- ================== DOTS ==================
local dotsFrame = Instance.new("Frame")
dotsFrame.Size = UDim2.new(1, 0, 0, 20)
dotsFrame.Position = UDim2.new(0, 0, 1, -30)
dotsFrame.BackgroundTransparency = 1
dotsFrame.Parent = main

local dotsLayout = Instance.new("UIListLayout")
dotsLayout.FillDirection = Enum.FillDirection.Horizontal
dotsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
dotsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
dotsLayout.Padding = UDim.new(0, 8)
dotsLayout.Parent = dotsFrame

local dots = {}
for i = 1, 3 do
    local dot = Instance.new("Frame")
    dot.Size = UDim2.new(0, 7, 0, 7)
    dot.BackgroundColor3 = state.uiButtonColor
    dot.BackgroundTransparency = 0.35
    dot.Parent = dotsFrame
    corner(dot, 5)
    table.insert(dots, dot)
end

-- ================== PAGE CONTAINER ==================
local pageContainer = Instance.new("Frame")
pageContainer.Size = UDim2.new(1, -20, 1, -140)
pageContainer.Position = UDim2.new(0, 10, 0, 98)
pageContainer.BackgroundTransparency = 1
pageContainer.ClipsDescendants = true
pageContainer.Parent = main

local pages = {}
local currentPage = 1
local totalPages = 3

local function createPage(titleText)
    local page = Instance.new("ScrollingFrame")
    page.Size = UDim2.new(1, 0, 1, 0)
    page.BackgroundTransparency = 1
    page.BorderSizePixel = 0
    page.ScrollBarThickness = 3
    page.ScrollBarImageColor3 = state.uiAccentColor
    page.CanvasSize = UDim2.new(0, 0, 0, 0)
    page.Visible = false
    page.Parent = pageContainer

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = page

    layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        page.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 10)
    end)

    page.Name = titleText
    table.insert(pages, page)
    return page
end

local page1 = createPage("ESP & Auras")
local page2 = createPage("Utilities")
local page3 = createPage("Settings")

local function updateTabs()
    for i, p in ipairs(pages) do
        p.Visible = (i == currentPage)
    end
    tabTitle.Text = pages[currentPage].Name
    -- активная точка крупнее и горит акцентом, остальные приглушены
    for i, d in ipairs(dots) do
        if i == currentPage then
            d.Size = UDim2.new(0, 10, 0, 10)
            d.BackgroundColor3 = state.uiAccentColor
            d.BackgroundTransparency = 0
        else
            d.Size = UDim2.new(0, 7, 0, 7)
            d.BackgroundColor3 = state.uiButtonColor
            d.BackgroundTransparency = 0.35
        end
    end
end

conn(leftBtn.MouseButton1Click:Connect(function()
    currentPage -= 1
    if currentPage < 1 then currentPage = totalPages end
    updateTabs()
end))
conn(rightBtn.MouseButton1Click:Connect(function()
    currentPage += 1
    if currentPage > totalPages then currentPage = 1 end
    updateTabs()
end))

-- ================== UI BUILDERS ==================
local orderCounter = 0
local function nextOrder() orderCounter += 1; return orderCounter end

-- заголовок секции: акцентная полоска + текст (без спецсимволов шрифта)
local function sectionLabel(text, parent)
    local wrap = Instance.new("Frame")
    wrap.Size = UDim2.new(1, -4, 0, 26)
    wrap.BackgroundTransparency = 1
    wrap.LayoutOrder = nextOrder()
    wrap.Parent = parent

    local bar = Instance.new("Frame")
    bar.Name = "SectionBar"
    bar.Size = UDim2.new(0, 4, 0, 16)
    bar.Position = UDim2.new(0, 0, 0.5, -8)
    bar.BackgroundColor3 = state.uiAccentColor
    bar.BorderSizePixel = 0
    bar.Parent = wrap
    corner(bar, 2)

    local lbl = Instance.new("TextLabel")
    lbl.Name = "SectionLabel"
    lbl.Size = UDim2.new(1, -12, 1, 0)
    lbl.Position = UDim2.new(0, 10, 0, 0)
    lbl.BackgroundTransparency = 1
    lbl.Text = text
    lbl.TextColor3 = state.uiAccentColor
    lbl.Font = Enum.Font.GothamBold
    lbl.TextSize = 14
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = wrap
    return lbl
end

-- общая hover-подсветка кнопок
local function bindHover(btn)
    btn.MouseEnter:Connect(function()
        if not state.uiHover then return end
        local base = btn:GetAttribute("baseColor") or state.uiButtonColor
        btn.BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.14)
    end)
    btn.MouseLeave:Connect(function()
        btn.BackgroundColor3 = btn:GetAttribute("baseColor") or state.uiButtonColor
    end)
end

local function makeButton(text, parent)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -4, 0, 38)
    btn.BackgroundColor3 = state.uiButtonColor
    btn.BorderSizePixel = 0
    btn.Text = text
    btn.TextColor3 = state.uiTextColor
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 15
    btn.AutoButtonColor = false
    btn.LayoutOrder = nextOrder()
    btn.Parent = parent
    btn:SetAttribute("baseColor", state.uiButtonColor)
    corner(btn, 8)
    bindHover(btn)
    return btn
end

local function toggleButton(text, initial, callback, parent)
    local btn = makeButton(text, parent)
    btn.TextXAlignment = Enum.TextXAlignment.Left

    local pad = Instance.new("UIPadding")
    pad.PaddingLeft = UDim.new(0, 12)
    pad.PaddingRight = UDim.new(0, 60)
    pad.Parent = btn

    local pill = Instance.new("Frame")
    pill.Name = "StatePill"
    pill.Size = UDim2.new(0, 40, 0, 20)
    pill.Position = UDim2.new(1, -50, 0.5, -10)
    pill.BackgroundColor3 = state.uiButtonColor
    pill.BorderSizePixel = 0
    pill.Parent = btn
    corner(pill, 10)

    local pillLabel = Instance.new("TextLabel")
    pillLabel.Size = UDim2.new(1, 0, 1, 0)
    pillLabel.BackgroundTransparency = 1
    pillLabel.Text = "OFF"
    pillLabel.TextColor3 = state.uiTextColor
    pillLabel.Font = Enum.Font.GothamBold
    pillLabel.TextSize = 11
    pillLabel.Parent = pill

    local isOn = initial
    local function refresh()
        btn:SetAttribute("isOn", isOn)
        pill.BackgroundColor3 = isOn and state.uiAccentColor or state.uiButtonColor
        pillLabel.Text = isOn and "ON" or "OFF"
        pillLabel.TextColor3 = isOn and state.uiBgColor or state.uiTextColor
    end
    btn.MouseButton1Click:Connect(function()
        isOn = not isOn
        refresh()
        safe(callback, isOn)
        saveSettings()
    end)
    refresh()
    return btn
end

local function colorRow(callback, parent)
    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, -4, 0, 32)
    row.BackgroundTransparency = 1
    row.LayoutOrder = nextOrder()
    row.Parent = parent
    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.Padding = UDim.new(0, 6)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = row
    for i, c in ipairs(palette) do
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 26, 0, 26)
        b.BackgroundColor3 = c
        b.BorderSizePixel = 0
        b.Text = ""
        b.AutoButtonColor = false
        b.LayoutOrder = i
        b.Parent = row
        b:SetAttribute("isSwatch", true)
        corner(b, 13)
        b.MouseButton1Click:Connect(function()
            safe(callback, c)
            saveSettings()
        end)
    end
    return row
end

-- строка "подпись + числовое поле" для speed/FOV
local function numberRow(text, get, minV, maxV, onChange, parent)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(1, 0, 0, 16)
    lbl.BackgroundTransparency = 1
    lbl.Text = text
    lbl.TextColor3 = state.uiAccentColor
    lbl.Font = Enum.Font.Gotham
    lbl.TextSize = 13
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.LayoutOrder = nextOrder()
    lbl.Parent = parent

    local box = Instance.new("TextBox")
    box.Size = UDim2.new(1, 0, 0, 34)
    box.BackgroundColor3 = state.uiButtonColor
    box.BorderSizePixel = 0
    box.Text = tostring(get())
    box.TextColor3 = state.uiTextColor
    box.Font = Enum.Font.Gotham
    box.TextSize = 15
    box.LayoutOrder = nextOrder()
    box.Parent = parent
    corner(box, 8)

    box.FocusLost:Connect(function()
        local n = tonumber(box.Text)
        if n and n >= minV and n <= maxV then
            onChange(n)
        else
            box.Text = tostring(get())
        end
        saveSettings()
    end)
    return box
end

-- ================== COLLAPSIBLE SECTION ==================
local function collapsibleSection(title, parent, startOpen, onToggle)
    local headerBtn = Instance.new("TextButton")
    headerBtn.Size = UDim2.new(1, -4, 0, 32)
    headerBtn.BackgroundColor3 = state.uiButtonColor
    headerBtn.BorderSizePixel = 0
    headerBtn.TextXAlignment = Enum.TextXAlignment.Left
    headerBtn.Font = Enum.Font.GothamBold
    headerBtn.TextSize = 14
    headerBtn.TextColor3 = state.uiAccentColor
    headerBtn.AutoButtonColor = true
    headerBtn.LayoutOrder = nextOrder()
    headerBtn.Parent = parent
    corner(headerBtn, 6)

    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 12)
    padding.Parent = headerBtn

    local container = Instance.new("Frame")
    container.Size = UDim2.new(1, -4, 0, 0)
    container.AutomaticSize = Enum.AutomaticSize.Y
    container.BackgroundTransparency = 1
    container.LayoutOrder = headerBtn.LayoutOrder
    container.Parent = parent

    local containerLayout = Instance.new("UIListLayout")
    containerLayout.Padding = UDim.new(0, 6)
    containerLayout.SortOrder = Enum.SortOrder.LayoutOrder
    containerLayout.Parent = container

    local containerPad = Instance.new("UIPadding")
    containerPad.PaddingLeft = UDim.new(0, 6)
    containerPad.PaddingRight = UDim.new(0, 2)
    containerPad.Parent = container

    local isOpen = startOpen and true or false

    local function refresh()
        headerBtn.Text = (isOpen and "▼ " or "▶ ") .. title
        container.Visible = isOpen
        if onToggle then onToggle(isOpen) end
    end

    headerBtn.MouseButton1Click:Connect(function()
        isOpen = not isOpen
        refresh()
        saveSettings()
    end)

    refresh()
    return headerBtn, container, function() return isOpen end
end

-- ================== ESP ==================
local espCache = {}

local function removeESP(player)
    local h = espCache[player]
    if h then h:Destroy() end
    espCache[player] = nil
end

local function applyESP(player)
    if player == LocalPlayer then return end
    local char = player.Character
    if not char then return end

    local cached = espCache[player]
    if cached and cached.Parent and cached.Adornee == char then return end
    if cached then cached:Destroy(); espCache[player] = nil end

    local h = Instance.new("Highlight")
    h.Name = "ESP_HL"
    h.Adornee = char
    h.OutlineColor = state.espOutline
    h.FillColor = state.espFill
    h.OutlineTransparency = state.espOutlineAlpha
    h.FillTransparency = state.espFillAlpha
    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    h.Parent = playerGui
    espCache[player] = h
end

local function clearESP()
    for p, h in pairs(espCache) do
        if h then h:Destroy() end
        espCache[p] = nil
    end
end

local function refreshESP()
    clearESP()
    if state.espEnabled then
        for _, p in ipairs(Players:GetPlayers()) do
            safe(applyESP, p)
        end
    end
end

local function updateESPColors()
    for _, h in pairs(espCache) do
        if h and h.Parent then
            h.OutlineColor = state.espOutline
            h.FillColor = state.espFill
            h.OutlineTransparency = state.espOutlineAlpha
            h.FillTransparency = state.espFillAlpha
        end
    end
end

local function watchPlayer(p)
    if p == LocalPlayer then return end
    p.CharacterAdded:Connect(function()
        task.wait(0.25)
        if state.espEnabled then safe(applyESP, p) end
    end)
    p.CharacterRemoving:Connect(function() removeESP(p) end)
end

for _, p in ipairs(Players:GetPlayers()) do watchPlayer(p) end
conn(Players.PlayerAdded:Connect(watchPlayer))
conn(Players.PlayerRemoving:Connect(removeESP))

-- ================== 3D AURAS ==================
local haloParts, spiralParts, stickParts, hStickParts, pulseParts = {}, {}, {}, {}, {}

-- меньше частей -> меньше записей CFrame в кадре
local HALO_SEGMENTS   = 16
local SPIRAL_SEGMENTS = 8

local function destroyHalo() for _, d in ipairs(haloParts) do if d.part then d.part:Destroy() end end; haloParts = {} end
local function destroySpiral() for _, d in ipairs(spiralParts) do if d.part then d.part:Destroy() end end; spiralParts = {} end
local function destroySticks() for _, d in ipairs(stickParts) do if d.part then d.part:Destroy() end end; stickParts = {} end
local function destroyHSticks() for _, d in ipairs(hStickParts) do if d.part then d.part:Destroy() end end; hStickParts = {} end
local function destroyPulse() for _, d in ipairs(pulseParts) do if d.part then d.part:Destroy() end end; pulseParts = {} end

local function setHaloColor(c) state.haloColor = c; for _, d in ipairs(haloParts) do if d.part then d.part.Color = c:Lerp(Color3.new(1, 1, 1), d.tint or 0) end end end
local function setSpiralColor(c) state.spiralColor = c; for _, d in ipairs(spiralParts) do if d.part then d.part.Color = c end end end
local function setSticksColor(c) state.sticksColor = c; for _, d in ipairs(stickParts) do if d.part then d.part.Color = c end end end
local function setHSticksColor(c) state.hSticksColor = c; for _, d in ipairs(hStickParts) do if d.part then d.part.Color = c end end end
local function setPulseColor(c) state.pulseColor = c; for _, d in ipairs(pulseParts) do if d.part then d.part.Color = c end end end

local function createHalo(character)
    destroyHalo()
    local head = character:FindFirstChild("Head")
    if not head then return end

    -- два кольца: нижнее вращается в одну сторону, верхнее — в другую и светлее
    local rings = {
        { radius = 1.05, dir = 1,  yOff = 0,    thickness = 0.16, tint = 0 },
        { radius = 1.30, dir = -1, yOff = 0.22, thickness = 0.11, tint = 0.45 },
    }
    for _, ring in ipairs(rings) do
        local segs = HALO_SEGMENTS
        local segmentLength = (2 * pi * ring.radius) / segs + 0.05
        for i = 1, segs do
            local p = Instance.new("Part")
            p.Name = "UtilityHalo"
            p.Size = Vector3.new(ring.thickness, ring.thickness, segmentLength)
            p.Material = Enum.Material.Neon
            p.Color = state.haloColor:Lerp(Color3.new(1, 1, 1), ring.tint)
            p.CanCollide = false
            p.CanQuery = false
            p.CanTouch = false
            p.Anchored = true
            p.CastShadow = false
            p.Parent = character
            haloParts[#haloParts + 1] = {
                part = p,
                baseAngle = (i / segs) * pi * 2,
                radius = ring.radius,
                dir = ring.dir,
                yOff = ring.yOff,
                tint = ring.tint,
            }
        end
    end
end

-- «импульс»: расходящиеся кольца-сферы вокруг персонажа
local function createPulse(character)
    destroyPulse()
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local count = mclamp(math.floor(tonumber(state.pulseCount) or 3), 1, 5)
    for i = 1, count do
        local p = Instance.new("Part")
        p.Name = "UtilityPulse"
        p.Shape = Enum.PartType.Ball
        p.Size = Vector3.new(1, 1, 1)
        p.Material = Enum.Material.Neon
        p.Color = state.pulseColor
        p.Anchored = true
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.CastShadow = false
        p.Transparency = 1
        p.Parent = character
        pulseParts[#pulseParts + 1] = { part = p, phase = (i - 1) / count }
    end
end

-- пересобрать пульс после смены количества
local function refreshPulse()
    if state.pulseEnabled and LocalPlayer.Character then
        createPulse(LocalPlayer.Character)
    end
end

local function createSpiral(character)
    destroySpiral()
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local segments = SPIRAL_SEGMENTS
    for ring = 1, 3 do
        local radius = 2.0 + ring * 0.3
        local yOffset = -0.5 + (ring - 2) * 1.2
        for i = 1, segments do
            local p = Instance.new("Part")
            p.Name = "UtilitySpiral"
            p.Size = Vector3.new(0.25, 0.25, 0.25)
            p.Shape = Enum.PartType.Ball
            p.Material = Enum.Material.Neon
            p.Color = state.spiralColor
            p.CanCollide = false
            p.CanQuery = false
            p.CanTouch = false
            p.Anchored = true
            p.Parent = character
            spiralParts[#spiralParts + 1] = {
                part = p,
                baseAngle = (i / segments) * pi * 2,
                radius = radius,
                yOffset = yOffset,
                ringSpeed = (ring % 2 == 0) and 1.5 or -1.5
            }
        end
    end
end

local function createSticks(character)
    destroySticks()
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return end
    local count = 6
    for i = 1, count do
        local p = Instance.new("Part")
        p.Name = "UtilityStick"
        p.Size = Vector3.new(0.15, 0.15, 2.2)
        p.Material = Enum.Material.Neon
        p.Color = state.sticksColor
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.Anchored = true
        p.Parent = character
        stickParts[#stickParts + 1] = {
            part = p,
            baseAngle = (i / count) * pi * 2,
            radius = 2.6,
            yOffset = 0,
            tilt = (i % 2 == 0) and 1 or -1,
            speed = 2.0
        }
    end
end

local function createHSticks(character)
    destroyHSticks()
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    local count = 4
    local baseRadius = 2.2
    local R15_padding = 1.0

    for i = 1, count do
        local p = Instance.new("Part")
        p.Name = "UtilityHStick"
        p.Size = Vector3.new(0.15, 0.15, 2.2)
        p.Material = Enum.Material.Neon
        p.Color = state.hSticksColor
        p.CanCollide = false
        p.CanQuery = false
        p.CanTouch = false
        p.Anchored = true
        p.CastShadow = false
        p.Parent = character

        hStickParts[#hStickParts + 1] = {
            part = p,
            baseAngle = (i / count) * pi * 2,
            -- реальный кламп вместо мёртвого math.max в горячем цикле
            radius = mclamp(baseRadius + R15_padding + math.random() * 0.4, 2.2, 4.0),
            yOffset = (math.random() - 0.5) * 1.4,
            speed = 1.6 * ((i % 2 == 0) and 1 or -1),
            wobbleSpeed = math.random() * 2 + 1,
            wobbleAmp = math.random() * 0.25
        }
    end
end

-- ================== NOCLIP ==================
local noclipConn, noclipChildConn = nil, nil
local noclipParts, noclipSaved = {}, {}
local setNoclip -- forward declaration

local function noclipScan(char)
    noclipParts = {}
    if not char then return end
    for _, p in ipairs(char:GetChildren()) do
        if p:IsA("BasePart") then
            noclipParts[#noclipParts + 1] = p
        end
    end
end

setNoclip = function(on)
    state.noclip = on
    if on then
        local char = LocalPlayer.Character
        noclipScan(char)
        if noclipConn then return end
        if char then
            noclipChildConn = conn(char.ChildAdded:Connect(function()
                if noclipConn then noclipScan(LocalPlayer.Character) end
            end))
        end
        noclipConn = conn(RunService.Stepped:Connect(function()
            for i = 1, #noclipParts do
                local p = noclipParts[i]
                if p.Parent and p.CanCollide then
                    noclipSaved[p] = true
                    p.CanCollide = false
                end
            end
        end))
    else
        if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
        if noclipChildConn then noclipChildConn:Disconnect(); noclipChildConn = nil end
        for p in pairs(noclipSaved) do
            if p.Parent then p.CanCollide = true end
        end
        noclipSaved = {}
    end
end

-- ================== ANIMATION ==================
local auraTime = 0
conn(RunService.RenderStepped:Connect(function(dt)
    local st = state
    local halo, spiral, sticks, hsticks = st.haloEnabled, st.spiralEnabled, st.sticksEnabled, st.hSticksEnabled
    local pulse = st.pulseEnabled
    if not (halo or spiral or sticks or hsticks or pulse) then return end
    auraTime += dt

    local char = LocalPlayer.Character
    if not char then return end
    local root = char:FindFirstChild("HumanoidRootPart")

    if halo then
        local head = char:FindFirstChild("Head")
        if head then
            local hp = head.Position
            local oy = 1.4 + sin(auraTime * 3) * 0.12
            local rot = auraTime * 0.8
            local tilt = sin(auraTime * 1.5) * 0.15
            for i = 1, #haloParts do
                local d = haloParts[i]
                local part = d.part
                if part and part.Parent then
                    local a = d.baseAngle + rot * d.dir
                    local cx, sx = cos(a), sin(a)
                    local px, pz = hp.X + cx * d.radius, hp.Z + sx * d.radius
                    local py = hp.Y + oy + (d.yOff or 0) + sx * tilt
                    part.CFrame = cfLook(
                        v3(px, py, pz),
                        v3(px - sx, py, pz + cx),
                        v3(cx * tilt * 0.5, 1, sx * tilt * 0.5)
                    )
                end
            end
        end
    end

    if not root then return end
    local rp = root.Position

    if spiral then
        for i = 1, #spiralParts do
            local d = spiralParts[i]
            local part = d.part
            if part and part.Parent then
                local a = d.baseAngle + auraTime * d.ringSpeed
                local wob = sin(auraTime * 2 + d.baseAngle) * 0.2
                part.CFrame = cfNew(v3(
                    rp.X + cos(a) * d.radius,
                    rp.Y + d.yOffset + wob,
                    rp.Z + sin(a) * d.radius
                ))
            end
        end
    end

    if sticks then
        for i = 1, #stickParts do
            local d = stickParts[i]
            local part = d.part
            if part and part.Parent then
                local a = d.baseAngle + auraTime * d.speed
                local bob = sin(auraTime * 2 + d.baseAngle) * 0.25
                local cx, sx = cos(a), sin(a)
                local px, py, pz = rp.X + cx * d.radius, rp.Y + d.yOffset + bob, rp.Z + sx * d.radius
                local dx, dy, dz = -sx, d.tilt, cx
                local m = sqrt(dx * dx + dy * dy + dz * dz)
                part.CFrame = cfLook(v3(px, py, pz), v3(px + dx / m, py + dy / m, pz + dz / m))
            end
        end
    end

    if hsticks then
        for i = 1, #hStickParts do
            local d = hStickParts[i]
            local part = d.part
            if part and part.Parent then
                local a = d.baseAngle + auraTime * d.speed
                local wobY = sin(auraTime * d.wobbleSpeed + d.baseAngle) * d.wobbleAmp
                local r = d.radius
                local cx, sx = cos(a), sin(a)
                local px, py, pz = rp.X + cx * r, rp.Y + d.yOffset + wobY, rp.Z + sx * r
                part.CFrame = cfLook(v3(px, py, pz), v3(px - sx, py, pz + cx))
            end
        end
    end

    if pulse then
        local pk = mclamp((tonumber(state.pulseAlpha) or 80) / 100, 0, 1)
        local pspeed = mclamp((tonumber(state.pulseSpeed) or 60) / 100, 0.05, 5)
        local pmax = mclamp(tonumber(state.pulseSize) or 10, 1, 60)
        for i = 1, #pulseParts do
            local d = pulseParts[i]
            local part = d.part
            if part and part.Parent then
                local t = (auraTime * pspeed * 0.8 + d.phase) % 1
                local size = 1 + t * pmax
                if state.pulseFlat then
                    part.Size = v3(size, size * 0.18, size)
                else
                    part.Size = v3(size, size, size)
                end
                part.Transparency = 1 - pk * (1 - t)
                part.CFrame = cfNew(rp + v3(0, 0.2, 0))
            end
        end
    end
end))

local setSpeedHack, applyFOV -- forward declarations (SPEED HACK / FOV определены ниже)

conn(LocalPlayer.CharacterAdded:Connect(function(char)
    task.wait(0.3)
    if state.haloEnabled then safe(createHalo, char) end
    if state.spiralEnabled then safe(createSpiral, char) end
    if state.sticksEnabled then safe(createSticks, char) end
    if state.hSticksEnabled then safe(createHSticks, char) end
    if state.pulseEnabled then safe(createPulse, char) end
    if state.espEnabled then safe(refreshESP) end
    if state.noclip then setNoclip(true) end
    if state.speedEnabled and setSpeedHack then setSpeedHack(true) end
    if (state.fovEnabled or state.stretchEnabled) and applyFOV then applyFOV() end
end))

-- ================== ANTI-AFK ==================
local antiAfkThread = nil

local function setAntiAfk(on)
    state.antiAfk = on
    if on then
        if antiAfkThread then return end
        antiAfkThread = task.spawn(function()
            while state.antiAfk do
                task.wait(60)
                if not state.antiAfk then break end
                pcall(function()
                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton1(Vector2.new())
                    local char = LocalPlayer.Character
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if hum then hum.Jump = true end
                end)
            end
            antiAfkThread = nil
        end)
    else
        if antiAfkThread then task.cancel(antiAfkThread); antiAfkThread = nil end
    end
end

-- ================== TELEPORT ==================
local function teleportTo(player)
    if not player or not player.Character then return end
    local char = LocalPlayer.Character
    if not char then return end
    local myRoot = char:FindFirstChild("HumanoidRootPart")
    local theirRoot = player.Character:FindFirstChild("HumanoidRootPart")
    if myRoot and theirRoot then
        myRoot.CFrame = theirRoot.CFrame * CFrame.new(0, 0, 3)
    end
end

-- ================== SPEED HACK ==================
local speedConn = nil
local baseWalk = {}

local function getHumanoid()
    local char = LocalPlayer.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end

setSpeedHack = function(on)
    state.speedEnabled = on
    if on then
        local hum = getHumanoid()
        if hum and baseWalk[hum] == nil then baseWalk[hum] = hum.WalkSpeed end
        if speedConn then return end
        speedConn = conn(RunService.Heartbeat:Connect(function()
            if not state.speedEnabled then return end
            local h = getHumanoid()
            if not h then return end
            if baseWalk[h] == nil then baseWalk[h] = h.WalkSpeed end
            if h.WalkSpeed ~= state.speedValue then
                h.WalkSpeed = state.speedValue
            end
        end))
    else
        if speedConn then speedConn:Disconnect(); speedConn = nil end
        local h = getHumanoid()
        if h and baseWalk[h] ~= nil then h.WalkSpeed = baseWalk[h] end
        baseWalk = {}
    end
end

-- ================== FOV / STRETCH ==================
-- «Растяжение экрана» = расширение FOV: настоящий aspect ratio клиент менять не даёт,
-- поэтому stretch работает как FOV * STRETCH_MULT (визуально «шире/растянутее»).
local FOV_DEFAULT  = (workspace.CurrentCamera and workspace.CurrentCamera.FieldOfView) or 70
local FOV_MAX      = 120
local STRETCH_MULT = 1.35

applyFOV = function()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local target = FOV_DEFAULT
    if state.fovEnabled or state.stretchEnabled then
        target = state.fovValue
        if state.stretchEnabled then target = target * STRETCH_MULT end
    end
    target = mclamp(target, 1, FOV_MAX)
    if math.abs(cam.FieldOfView - target) > 0.01 then
        cam.FieldOfView = target
    end
end

-- игры иногда сами сбрасывают FOV, поэтому держим значение, пока включено
conn(RunService.RenderStepped:Connect(function()
    if state.fovEnabled or state.stretchEnabled then
        applyFOV()
    end
end))

conn(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
    applyFOV()
end))

-- ================== ORBIT PLAYER ==================
local refreshOrbitBtn, refreshOrbitQuickBtn -- forward declarations (определяются при сборке страниц)

local function refreshOrbitUI()
    if refreshOrbitBtn then refreshOrbitBtn() end
    if refreshOrbitQuickBtn then refreshOrbitQuickBtn() end
end

local orbitConn, orbitTargetPlayer, orbitCenter = nil, nil, nil
local orbitAngle = 0
local orbitRunning = false

local function findPlayerByName(name)
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name:lower() == name:lower() then return p end
    end
    return nil
end

local function setOrbitRunning(v)
    orbitRunning = v
    state.orbitEnabled = v
    refreshOrbitUI()
end

local function stopOrbit()
    if orbitConn then
        orbitConn:Disconnect()
        orbitConn = nil
    end
    orbitTargetPlayer, orbitCenter = nil, nil
    setOrbitRunning(false)
end

local function startOrbit(targetName)
    if orbitConn then
        orbitConn:Disconnect()
        orbitConn = nil
    end
    orbitTargetPlayer, orbitCenter, orbitAngle = nil, nil, 0

    if targetName and targetName ~= "" then
        orbitTargetPlayer = findPlayerByName(targetName)
        if not orbitTargetPlayer then
            warn("[VoidPulse] orbit target not found: " .. targetName)
            setOrbitRunning(false)
            return false
        end
    end

    local mc = LocalPlayer.Character
    local mr = mc and mc:FindFirstChild("HumanoidRootPart")
    if not mr then
        setOrbitRunning(false)
        return false
    end
    orbitCenter = mr.Position -- центр фиксируется один раз, иначе игрок улетает

    setOrbitRunning(true)
    orbitConn = conn(RunService.Heartbeat:Connect(function(dt)
        if not orbitRunning then return end
        local c = LocalPlayer.Character
        local r = c and c:FindFirstChild("HumanoidRootPart")
        if not r then stopOrbit(); return end

        local center, y
        if orbitTargetPlayer then
            local tc = orbitTargetPlayer.Character
            local tr = tc and tc:FindFirstChild("HumanoidRootPart")
            if not tr then stopOrbit(); return end
            center = tr.Position
            y = center.Y + 3
        else
            center = orbitCenter or r.Position
            y = r.Position.Y
        end

        orbitAngle += dt * state.orbitSpeed
        local a = orbitAngle
        r.CFrame = cfLook(
            v3(center.X + cos(a) * state.orbitRadius, y, center.Z + sin(a) * state.orbitRadius),
            v3(center.X, y, center.Z)
        )
    end))
    return true
end

-- ================== REJOIN ==================
local function rejoinServer()
    local placeId = game.PlaceId
    local jobId = game.JobId
    -- TeleportToPlaceInstance доступен только серверу: с клиента это pcall + warn
    if jobId and jobId ~= "" then
        local ok = pcall(function()
            TeleportService:TeleportToPlaceInstance(placeId, jobId, LocalPlayer)
        end)
        if not ok then
            ok = pcall(function() TeleportService:Teleport(placeId, LocalPlayer) end)
        end
        if not ok then warn("[VoidPulse] rejoin failed") end
    else
        local ok = pcall(function() TeleportService:Teleport(placeId, LocalPlayer) end)
        if not ok then warn("[VoidPulse] rejoin failed") end
    end
end

-- ================== SKY & FOG ==================
-- снимок ДО любых правок: нужен и для Default, и для destroyAll
local LIGHT0 = {
    clock = Lighting.ClockTime,
    brightness = Lighting.Brightness,
    ambient = Lighting.Ambient,
    outdoor = Lighting.OutdoorAmbient,
    diffuse = Lighting.EnvironmentDiffuseScale,
    specular = Lighting.EnvironmentSpecularScale
}

-- один Atmosphere на все режимы: Roblox использует только первый в Lighting
local function setAtmosphere(space, fog)
    local atm = Lighting:FindFirstChild("UtilityAtmosphere")
    if not (space or fog) then
        if atm then atm:Destroy() end
        return
    end
    if not atm then
        atm = Instance.new("Atmosphere")
        atm.Name = "UtilityAtmosphere"
        atm.Parent = Lighting
    end
    -- параметры из слайдеров (0-100), с клампом под допустимые диапазоны Roblox
    atm.Density = mclamp((tonumber(state.atmoDensity) or 25) / 100, 0, 1)
    atm.Haze = mclamp((tonumber(state.atmoHaze) or 15) / 10, 0, 10)
    atm.Offset = mclamp((tonumber(state.atmoOffset) or 10) / 100, -1, 1)
    atm.Glare = mclamp((tonumber(state.atmoGlare) or 20) / 100, 0, 1)
    if fog then
        atm.Color, atm.Decay = Color3.fromRGB(120, 120, 120), Color3.fromRGB(80, 80, 80)
    else
        atm.Color, atm.Decay = Color3.fromRGB(80, 90, 140), Color3.fromRGB(120, 130, 180)
    end
end

-- пост-эффекты: Bloom / ColorCorrection / SunRays
local function applyPostFX()
    local wantCC = state.fxCC or state.skyMode == "Space" or state.skyMode == "Aurora" or state.skyMode == "Cyber"
    local wantBloom = state.fxBloom or state.skyMode == "Space" or state.skyMode == "Aurora"

    local cc = Lighting:FindFirstChild("UtilityColorCorrection")
    if wantCC then
        if not cc then
            cc = Instance.new("ColorCorrectionEffect")
            cc.Name = "UtilityColorCorrection"
            cc.Parent = Lighting
        end
        cc.TintColor = state.skyColor
        cc.Brightness = 0.04
        cc.Contrast = 0.09
        cc.Saturation = 0.18
    elseif cc then
        cc:Destroy()
    end

    local bloom = Lighting:FindFirstChild("UtilityBloom")
    if wantBloom then
        if not bloom then
            bloom = Instance.new("BloomEffect")
            bloom.Name = "UtilityBloom"
            bloom.Parent = Lighting
        end
        bloom.Intensity = state.fxBloom and 0.7 or 0.4
        bloom.Size = 26
        bloom.Threshold = 1.05
    elseif bloom then
        bloom:Destroy()
    end

    local rays = Lighting:FindFirstChild("UtilitySunRays")
    if state.fxSunRays then
        if not rays then
            rays = Instance.new("SunRaysEffect")
            rays.Name = "UtilitySunRays"
            rays.Parent = Lighting
        end
        rays.Intensity = 0.14
        rays.Spread = 0.7
    elseif rays then
        rays:Destroy()
    end
end

local function applySky(mode)
    state.skyMode = mode
    for _, obj in ipairs(Lighting:GetChildren()) do
        local n = obj.Name
        if n == "UtilityAtmosphere" or n == "UtilityColorCorrection"
            or n == "UtilitySky" or n == "UtilityBloom" or n == "UtilityGrayFog"
            or n == "UtilitySunRays" then
            obj:Destroy()
        end
    end

    if mode == "Default" then
        Lighting.ClockTime = LIGHT0.clock
        Lighting.Brightness = LIGHT0.brightness
        Lighting.OutdoorAmbient = LIGHT0.outdoor
        Lighting.Ambient = LIGHT0.ambient
    elseif mode == "Day" then
        Lighting.ClockTime = 12; Lighting.Brightness = 3
        Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 150)
        Lighting.Ambient = Color3.fromRGB(90, 90, 90)
    elseif mode == "Night" then
        Lighting.ClockTime = 0; Lighting.Brightness = 1
        Lighting.OutdoorAmbient = Color3.fromRGB(30, 30, 50)
        Lighting.Ambient = Color3.fromRGB(20, 20, 35)
    elseif mode == "Sunset" then
        Lighting.ClockTime = 18; Lighting.Brightness = 2
        Lighting.OutdoorAmbient = Color3.fromRGB(150, 100, 80)
        Lighting.Ambient = Color3.fromRGB(90, 60, 50)
    elseif mode == "Aurora" then
        Lighting.ClockTime = 0
        Lighting.Brightness = 1.6
        Lighting.OutdoorAmbient = Color3.fromRGB(60, 110, 120)
        Lighting.Ambient = Color3.fromRGB(30, 60, 70)
    elseif mode == "Cyber" then
        Lighting.ClockTime = 1
        Lighting.Brightness = 1.5
        Lighting.OutdoorAmbient = Color3.fromRGB(110, 50, 140)
        Lighting.Ambient = Color3.fromRGB(60, 25, 80)
    elseif mode == "Space" then
        Lighting.ClockTime = 0
        Lighting.Brightness = 1.2
        Lighting.OutdoorAmbient = Color3.fromRGB(70, 80, 130)
        Lighting.Ambient = Color3.fromRGB(40, 45, 80)
        Lighting.EnvironmentDiffuseScale = 0.4
        Lighting.EnvironmentSpecularScale = 0.4

        local starSky = Instance.new("Sky")
        starSky.Name = "UtilitySky"
        starSky.SkyboxBk = "rbxassetid://159454299"
        starSky.SkyboxDn = "rbxassetid://159454296"
        starSky.SkyboxFt = "rbxassetid://159454293"
        starSky.SkyboxLf = "rbxassetid://159454286"
        starSky.SkyboxRt = "rbxassetid://159454300"
        starSky.SkyboxUp = "rbxassetid://159454288"
        starSky.StarCount = 5000
        starSky.CelestialBodiesShown = true
        starSky.MoonAngularSize = 11
        starSky.SunAngularSize = 11
        starSky.Parent = Lighting
    end

    if mode ~= "Space" then
        -- без этого после Space мир навсегда остаётся затемнённым
        Lighting.EnvironmentDiffuseScale = LIGHT0.diffuse
        Lighting.EnvironmentSpecularScale = LIGHT0.specular
    end

    applyPostFX()
    setAtmosphere(mode == "Space", state.grayFogEnabled)
    saveSettings()
end

local function setGrayFog(on)
    state.grayFogEnabled = on
    setAtmosphere(state.skyMode == "Space", on)
    saveSettings()
end

local function applySkyColor(c)
    state.skyColor = c
    if state.skyMode == "Space" then
        applySky("Space")
    else
        Lighting.OutdoorAmbient = c
        saveSettings()
    end
end

-- ================== СНЕГ ВОКРУГ КАМЕРЫ ==================
local snowPart, snowConn = nil, nil

local function setSnow(on)
    state.snowEnabled = on
    if on then
        if snowPart then return end
        snowPart = Instance.new("Part")
        snowPart.Name = "VoidPulseSnow"
        snowPart.Size = Vector3.new(0.2, 0.2, 0.2)
        snowPart.Transparency = 1
        snowPart.CanCollide = false
        snowPart.CanQuery = false
        snowPart.CanTouch = false
        snowPart.Anchored = true
        snowPart.Parent = workspace

        local emitter = Instance.new("ParticleEmitter")
        emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
        emitter.Rate = 140
        emitter.Lifetime = NumberRange.new(4, 7)
        emitter.Speed = NumberRange.new(6, 12)
        emitter.SpreadAngle = Vector2.new(25, 25)
        emitter.Rotation = NumberRange.new(0, 360)
        emitter.RotSpeed = NumberRange.new(-40, 40)
        emitter.Size = NumberSequence.new(0.35)
        emitter.Transparency = NumberSequence.new(0.25)
        emitter.Color = ColorSequence.new(Color3.fromRGB(235, 245, 255))
        emitter.EmissionDirection = Enum.NormalId.Bottom
        emitter.Parent = snowPart

        snowConn = conn(RunService.RenderStepped:Connect(function()
            local cam = workspace.CurrentCamera
            if not cam or not snowPart then return end
            snowPart.CFrame = cam.CFrame * CFrame.new(0, 14, -10)
        end))
    else
        if snowConn then snowConn:Disconnect(); snowConn = nil end
        if snowPart then snowPart:Destroy(); snowPart = nil end
    end
end

-- ================== RADAR (minimap) ==================
local RADAR_SIZE = 180
local RADAR_RANGE = 120

local radarFrame = Instance.new("Frame")
radarFrame.Name = "UtilityRadar"
radarFrame.Size = UDim2.new(0, RADAR_SIZE, 0, RADAR_SIZE)
radarFrame.Position = UDim2.new(0, 20, 1, -RADAR_SIZE - 20)
radarFrame.BackgroundColor3 = Color3.fromRGB(12, 12, 18)
radarFrame.BackgroundTransparency = 0.15
radarFrame.BorderSizePixel = 0
radarFrame.Visible = state.radarVisible
radarFrame.Active = true
radarFrame.Parent = gui
corner(radarFrame, 14)

local radarStroke = Instance.new("UIStroke")
radarStroke.Color = state.uiAccentColor
radarStroke.Thickness = 1.5
radarStroke.Transparency = 0.2
radarStroke.Parent = radarFrame

local radarTitle = Instance.new("TextLabel")
radarTitle.Size = UDim2.new(1, 0, 0, 22)
radarTitle.Position = UDim2.new(0, 0, 0, 4)
radarTitle.BackgroundTransparency = 1
radarTitle.Text = "RADAR"
radarTitle.TextColor3 = Color3.fromRGB(180, 180, 200)
radarTitle.Font = Enum.Font.GothamBold
radarTitle.TextSize = 12
radarTitle.Parent = radarFrame

local radarClip = Instance.new("Frame")
radarClip.Size = UDim2.new(1, -20, 1, -40)
radarClip.Position = UDim2.new(0, 10, 0, 28)
radarClip.BackgroundTransparency = 1
radarClip.ClipsDescendants = true
radarClip.Parent = radarFrame

local outerCircle = Instance.new("Frame")
outerCircle.Size = UDim2.new(1, 0, 1, 0)
outerCircle.Position = UDim2.new(0, 0, 0, 0)
outerCircle.BackgroundTransparency = 1
outerCircle.Parent = radarClip
corner(outerCircle, 9999)
local outerCircleStroke = Instance.new("UIStroke")
outerCircleStroke.Color = Color3.fromRGB(60, 60, 80)
outerCircleStroke.Thickness = 1
outerCircleStroke.Transparency = 0.3
outerCircleStroke.Parent = outerCircle

local innerCircle = Instance.new("Frame")
innerCircle.Size = UDim2.new(0.5, 0, 0.5, 0)
innerCircle.Position = UDim2.new(0.25, 0, 0.25, 0)
innerCircle.BackgroundTransparency = 1
innerCircle.Parent = radarClip
corner(innerCircle, 9999)
local innerCircleStroke = Instance.new("UIStroke")
innerCircleStroke.Color = Color3.fromRGB(60, 60, 80)
innerCircleStroke.Thickness = 1
innerCircleStroke.Transparency = 0.5
innerCircleStroke.Parent = innerCircle

local playerDot = Instance.new("Frame")
playerDot.Size = UDim2.new(0, 8, 0, 8)
playerDot.Position = UDim2.new(0.5, -4, 0.5, -4)
playerDot.BackgroundColor3 = Color3.fromRGB(60, 255, 100)
playerDot.BorderSizePixel = 0
playerDot.Parent = radarClip
corner(playerDot, 4)

local enemyContainer = Instance.new("Frame")
enemyContainer.Size = UDim2.new(1, 0, 1, 0)
enemyContainer.BackgroundTransparency = 1
enemyContainer.Parent = radarClip

-- сетка радара: перекрестие и подпись дальности
local radarCrossH = Instance.new("Frame")
radarCrossH.Size = UDim2.new(1, -16, 0, 1)
radarCrossH.Position = UDim2.new(0, 8, 0.5, 0)
radarCrossH.BackgroundColor3 = Color3.fromRGB(70, 70, 95)
radarCrossH.BackgroundTransparency = 0.7
radarCrossH.BorderSizePixel = 0
radarCrossH.Parent = radarClip

local radarCrossV = Instance.new("Frame")
radarCrossV.Size = UDim2.new(0, 1, 1, -16)
radarCrossV.Position = UDim2.new(0.5, 0, 0, 8)
radarCrossV.BackgroundColor3 = Color3.fromRGB(70, 70, 95)
radarCrossV.BackgroundTransparency = 0.7
radarCrossV.BorderSizePixel = 0
radarCrossV.Parent = radarClip

local radarRangeLbl = Instance.new("TextLabel")
radarRangeLbl.Size = UDim2.new(1, 0, 0, 14)
radarRangeLbl.Position = UDim2.new(0, 0, 1, -16)
radarRangeLbl.BackgroundTransparency = 1
radarRangeLbl.Text = "RANGE 120"
radarRangeLbl.TextColor3 = Color3.fromRGB(110, 110, 130)
radarRangeLbl.Font = Enum.Font.Gotham
radarRangeLbl.TextSize = 9
radarRangeLbl.Parent = radarFrame

local radarDots = {}

local radarToggle = Instance.new("TextButton")
radarToggle.Size = UDim2.new(0, 26, 0, 26)
radarToggle.Position = UDim2.new(1, -32, 0, 6)
radarToggle.BackgroundColor3 = state.uiButtonColor
radarToggle.BorderSizePixel = 0
radarToggle.Text = "×"
radarToggle.TextColor3 = state.uiTextColor
radarToggle.Font = Enum.Font.GothamBold
radarToggle.TextSize = 16
radarToggle.ZIndex = 5
radarToggle.Parent = radarFrame
corner(radarToggle, 6)

radarToggle.MouseButton1Click:Connect(function()
    state.radarVisible = not state.radarVisible
    radarFrame.Visible = state.radarVisible
    saveSettings()
end)

local radarShowBtn = Instance.new("TextButton")
radarShowBtn.Size = UDim2.new(0, 40, 0, 40)
radarShowBtn.Position = UDim2.new(0, 20, 1, -60)
radarShowBtn.BackgroundColor3 = state.uiBgColor
radarShowBtn.BackgroundTransparency = 0.2
radarShowBtn.BorderSizePixel = 0
radarShowBtn.Text = "R"
radarShowBtn.TextColor3 = state.uiAccentColor
radarShowBtn.Font = Enum.Font.GothamBold
radarShowBtn.TextSize = 16
radarShowBtn.Visible = not state.radarVisible
radarShowBtn.Parent = gui
corner(radarShowBtn, 20)
local showStroke = Instance.new("UIStroke")
showStroke.Color = state.uiAccentColor
showStroke.Thickness = 1.5
showStroke.Transparency = 0.2
showStroke.Parent = radarShowBtn

radarShowBtn.MouseButton1Click:Connect(function()
    state.radarVisible = true
    radarFrame.Visible = true
    radarShowBtn.Visible = false
    saveSettings()
end)

-- ---- расчёт радара: 20 Гц вместо каждого кадра ----
local RADAR_HZ    = 20
local RADAR_STEP  = 1 / RADAR_HZ
local RADAR_HALF  = (RADAR_SIZE - 40) / 2
local RADAR_SCALE = RADAR_HALF / RADAR_RANGE
local RADAR_HALF2 = RADAR_HALF * RADAR_HALF
local radarClock  = 0

local radarPlayers = {}
local function rebuildRadarPlayers()
    local t = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then t[#t + 1] = p end
    end
    radarPlayers = t
end
rebuildRadarPlayers()
conn(Players.PlayerAdded:Connect(rebuildRadarPlayers))
conn(Players.PlayerRemoving:Connect(rebuildRadarPlayers))

local function newRadarDot()
    local frame = Instance.new("Frame")
    frame.Size = UDim2.new(0, 7, 0, 7)
    frame.BackgroundColor3 = Color3.fromRGB(255, 70, 70)
    frame.BorderSizePixel = 0
    frame.AnchorPoint = Vector2.new(0.5, 0.5)
    frame.Parent = enemyContainer
    corner(frame, 4)
    local s = Instance.new("UIStroke")
    s.Color = Color3.fromRGB(0, 0, 0)
    s.Thickness = 1
    s.Transparency = 0.5
    s.Parent = frame
    return { frame = frame, stroke = s }
end

local function updateRadar()
    if not state.radarVisible then
        radarShowBtn.Visible = true
        return
    end
    radarShowBtn.Visible = false

    local char = LocalPlayer.Character
    local myRoot = char and char:FindFirstChild("HumanoidRootPart")
    if not myRoot then return end

    local look = myRoot.CFrame.LookVector
    local lx, lz = look.X, look.Z
    local mag = sqrt(lx * lx + lz * lz)
    if mag < 0.01 then return end
    lx, lz = lx / mag, lz / mag
    local rx, rz = -lz, lx -- right = look x up (было зеркально: (lz, -lx))

    local mp = myRoot.Position
    local mx, mz = mp.X, mp.Z

    local active = {}
    for i = 1, #radarPlayers do
        local p = radarPlayers[i]
        local c = p.Character
        local r = c and c:FindFirstChild("HumanoidRootPart")
        if r then
            active[p] = true
            local pp = r.Position
            local dx, dz = pp.X - mx, pp.Z - mz
            local px = (dx * rx + dz * rz) * RADAR_SCALE
            local py = -(dx * lx + dz * lz) * RADAR_SCALE

            local d = radarDots[p]
            if px * px + py * py > RADAR_HALF2 then
                if d then d.frame.Visible = false end
            else
                if not d or not d.frame.Parent then
                    d = newRadarDot()
                    radarDots[p] = d
                end
                local f = d.frame
                f.Visible = true
                f.Position = UDim2.new(0.5, px, 0.5, py)
            end
        end
    end

    for p, d in pairs(radarDots) do
        if not active[p] then
            d.frame:Destroy()
            radarDots[p] = nil
        end
    end
end

conn(RunService.RenderStepped:Connect(function(dt)
    radarClock += dt
    if radarClock < RADAR_STEP then return end
    radarClock -= RADAR_STEP
    updateRadar()
end))

-- forward declarations: профиль строится ниже, при сборке страниц
local profileStroke, profileName, profileFrame

-- ================== UI COLORS ==================
local function updateUIColors()
    main.BackgroundColor3 = state.uiBgColor
    stroke.Color = state.uiAccentColor

    -- тема: прозрачность, скругление, свечение, градиент шапки
    local opac = mclamp((tonumber(state.uiOpacity) or 92) / 100, 0.4, 1)
    main.BackgroundTransparency = 1 - opac
    header.BackgroundTransparency = 1 - opac
    mainCorner.CornerRadius = UDim.new(0, tonumber(state.uiCorner) or 12)
    headerCorner.CornerRadius = UDim.new(0, tonumber(state.uiCorner) or 12)
    stroke.Thickness = state.uiGlow and 2.5 or 1.5
    stroke.Transparency = state.uiGlow and 0.15 or 0.5
    headerGradient.Enabled = state.uiGradient and true or false
    headerGradient.Color = ColorSequence.new(state.uiAccentColor:Lerp(state.uiHeaderColor, 0.3), state.uiHeaderColor)
    headerAccent.BackgroundColor3 = state.uiAccentColor
    headerVersion.TextColor3 = state.uiAccentColor:Lerp(state.uiTextColor, 0.5)
    headerClose.BackgroundColor3 = state.uiButtonColor
    headerClose.TextColor3 = state.uiTextColor

    header.BackgroundColor3 = state.uiHeaderColor
    headerLabel.TextColor3 = state.uiAccentColor
    leftBtn.BackgroundColor3 = state.uiButtonColor
    rightBtn.BackgroundColor3 = state.uiButtonColor
    tabTitle.TextColor3 = state.uiTextColor

    updateTabs() -- пересобрать подсветку точек после смены акцента

    radarStroke.Color = state.uiAccentColor
    radarToggle.BackgroundColor3 = state.uiButtonColor
    radarToggle.TextColor3 = state.uiTextColor
    radarShowBtn.BackgroundColor3 = state.uiBgColor
    radarShowBtn.TextColor3 = state.uiAccentColor
    showStroke.Color = state.uiAccentColor
    if profileStroke then profileStroke.Color = state.uiAccentColor end
    if profileName then profileName.TextColor3 = state.uiAccentColor end
    if profileFrame then profileFrame.BackgroundColor3 = state.uiButtonColor end

    for _, page in ipairs(pages) do
        page.ScrollBarImageColor3 = state.uiAccentColor
        -- подписи-заголовки секций (прямые дети страницы)
        for _, child in ipairs(page:GetChildren()) do
            if child:IsA("TextLabel") and child.Text ~= "" then
                child.TextColor3 = state.uiAccentColor
            end
        end
        -- кнопки и поля ввода, включая свёрнутые секции (TP / Orbit)
        for _, child in ipairs(page:GetDescendants()) do
            if child:IsA("TextButton") and child:GetAttribute("isSwatch") ~= true then
                child.TextColor3 = state.uiTextColor
                child:SetAttribute("baseColor", state.uiButtonColor)
                child.BackgroundColor3 = state.uiButtonColor
                local pill = child:FindFirstChild("StatePill")
                if pill then
                    local on = child:GetAttribute("isOn") == true
                    local pl = pill:FindFirstChildOfClass("TextLabel")
                    pill.BackgroundColor3 = on and state.uiAccentColor or state.uiButtonColor
                    if pl then
                        pl.Text = on and "ON" or "OFF"
                        pl.TextColor3 = on and state.uiBgColor or state.uiTextColor
                    end
                end
            elseif child:IsA("TextLabel") and child.Name == "SectionLabel" then
                child.TextColor3 = state.uiAccentColor
            elseif child:IsA("Frame") and child.Name == "SectionBar" then
                child.BackgroundColor3 = state.uiAccentColor
            elseif child:IsA("TextBox") then
                child.BackgroundColor3 = state.uiButtonColor
                child.TextColor3 = state.uiTextColor
            end
        end
    end
end

-- ================== BUILD PAGES ==================
-- PAGE 1: ESP & Auras
-- ===== Профиль: аватар в полный рост =====
local profileFrame = Instance.new("Frame")
profileFrame.Name = "VoidPulseProfile"
profileFrame.Size = UDim2.new(1, -4, 0, 170)
profileFrame.BackgroundColor3 = state.uiButtonColor
profileFrame.BackgroundTransparency = 0.15
profileFrame.BorderSizePixel = 0
profileFrame.LayoutOrder = nextOrder()
profileFrame.Parent = page1
corner(profileFrame, 8)

local profileGradient = Instance.new("UIGradient")
profileGradient.Color = ColorSequence.new(state.uiAccentColor:Lerp(state.uiButtonColor, 0.85), state.uiButtonColor)
profileGradient.Rotation = 90
profileGradient.Parent = profileFrame

profileStroke = Instance.new("UIStroke")
profileStroke.Color = state.uiAccentColor
profileStroke.Thickness = 1
profileStroke.Transparency = 0.4
profileStroke.Parent = profileFrame

local profileAvatar = Instance.new("ImageLabel")
profileAvatar.Name = "VoidPulseProfileAvatar"
profileAvatar.Size = UDim2.new(0, 120, 1, -12)
profileAvatar.Position = UDim2.new(0, 6, 0, 6)
profileAvatar.BackgroundTransparency = 1
profileAvatar.Image = "rbxthumb://type=Avatar&id=" .. tostring(LocalPlayer.UserId) .. "&w=420&h=420"
profileAvatar.ScaleType = Enum.ScaleType.Fit
profileAvatar.Parent = profileFrame

profileName = Instance.new("TextLabel")
profileName.Size = UDim2.new(1, -140, 0, 26)
profileName.Position = UDim2.new(0, 132, 0, 16)
profileName.BackgroundTransparency = 1
profileName.Text = LocalPlayer.DisplayName
profileName.TextColor3 = state.uiAccentColor
profileName.Font = Enum.Font.GothamBold
profileName.TextSize = 18
profileName.TextXAlignment = Enum.TextXAlignment.Left
profileName.TextTruncate = Enum.TextTruncate.AtEnd
profileName.Parent = profileFrame

local profileUser = Instance.new("TextLabel")
profileUser.Size = UDim2.new(1, -140, 0, 18)
profileUser.Position = UDim2.new(0, 132, 0, 44)
profileUser.BackgroundTransparency = 1
profileUser.Text = "@" .. LocalPlayer.Name .. "  |  ID " .. tostring(LocalPlayer.UserId)
profileUser.TextColor3 = state.uiTextColor
profileUser.Font = Enum.Font.Gotham
profileUser.TextSize = 12
profileUser.TextXAlignment = Enum.TextXAlignment.Left
profileUser.TextTruncate = Enum.TextTruncate.AtEnd
profileUser.Parent = profileFrame

local profileHint = Instance.new("TextLabel")
profileHint.Size = UDim2.new(1, -140, 0, 18)
profileHint.Position = UDim2.new(0, 132, 0, 68)
profileHint.BackgroundTransparency = 1
profileHint.Text = "Полный рост | обновляется при запуске"
profileHint.TextColor3 = Color3.fromRGB(150, 150, 160)
profileHint.Font = Enum.Font.Gotham
profileHint.TextSize = 11
profileHint.TextXAlignment = Enum.TextXAlignment.Left
profileHint.TextTruncate = Enum.TextTruncate.AtEnd
profileHint.Parent = profileFrame

-- мгновенный rbxthumb уже стоит, затем официальный thumbnail, если API ответит
task.spawn(function()
    local ok, image = pcall(function()
        return Players:GetUserThumbnailAsync(
            LocalPlayer.UserId,
            Enum.ThumbnailType.Avatar,
            Enum.ThumbnailSize.Size420x420
        )
    end)
    if ok and type(image) == "string" and image ~= "" then
        profileAvatar.Image = image
    end
end)

sectionLabel("ESP", page1)
toggleButton("ESP", state.espEnabled, function(on) state.espEnabled = on; refreshESP() end, page1)
sectionLabel("ESP Outline Color", page1)
colorRow(function(c) state.espOutline = c; updateESPColors() end, page1)
sectionLabel("ESP Fill Color", page1)
colorRow(function(c) state.espFill = c; updateESPColors() end, page1)

sectionLabel("3D Auras", page1)
toggleButton("Halo", state.haloEnabled, function(on)
    state.haloEnabled = on
    if on then
        if LocalPlayer.Character then safe(createHalo, LocalPlayer.Character) end
    else
        destroyHalo()
    end
end, page1)
colorRow(function(c) setHaloColor(c) end, page1)

toggleButton("Spirals", state.spiralEnabled, function(on)
    state.spiralEnabled = on
    if on then
        if LocalPlayer.Character then safe(createSpiral, LocalPlayer.Character) end
    else
        destroySpiral()
    end
end, page1)
colorRow(function(c) setSpiralColor(c) end, page1)

toggleButton("Sticks", state.sticksEnabled, function(on)
    state.sticksEnabled = on
    if on then
        if LocalPlayer.Character then safe(createSticks, LocalPlayer.Character) end
    else
        destroySticks()
    end
end, page1)
colorRow(function(c) setSticksColor(c) end, page1)

toggleButton("Horizontal Sticks", state.hSticksEnabled, function(on)
    state.hSticksEnabled = on
    if on then
        if LocalPlayer.Character then safe(createHSticks, LocalPlayer.Character) end
    else
        destroyHSticks()
    end
end, page1)
colorRow(function(c) setHSticksColor(c) end, page1)

toggleButton("Pulse", state.pulseEnabled, function(on)
    state.pulseEnabled = on
    if on then
        if LocalPlayer.Character then safe(createPulse, LocalPlayer.Character) end
    else
        destroyPulse()
    end
end, page1)
colorRow(function(c) setPulseColor(c) end, page1)
numberRow("Pulse Opacity (0-100)", function() return state.pulseAlpha end, 0, 100, function(n)
    state.pulseAlpha = n
end, page1)
numberRow("Pulse Speed (10-300)", function() return state.pulseSpeed end, 10, 300, function(n)
    state.pulseSpeed = n
end, page1)
numberRow("Pulse Size (2-30)", function() return state.pulseSize end, 2, 30, function(n)
    state.pulseSize = n
end, page1)
numberRow("Pulse Count (1-5)", function() return state.pulseCount end, 1, 5, function(n)
    state.pulseCount = math.floor(n)
    refreshPulse()
end, page1)
toggleButton("Pulse Ring (плоское кольцо)", state.pulseFlat, function(on)
    state.pulseFlat = on
end, page1)

-- PAGE 1 (дополнение): Sky & Time + цвет атмосферы
sectionLabel("Sky & Time", page1)
local skyButtons = {
    { "Day", "Day" }, { "Night", "Night" }, { "Sunset", "Sunset" },
    { "Space", "Space" }, { "Aurora", "Aurora" }, { "Cyber", "Cyber" },
    { "Default", "Default" }
}
for _, data in ipairs(skyButtons) do
    local b = makeButton(data[1], page1)
    b.MouseButton1Click:Connect(function() applySky(data[2]) end)
end
sectionLabel("Sky / Atmosphere Color", page1)
colorRow(function(c) applySkyColor(c) end, page1)

sectionLabel("Sky Effects", page1)
toggleButton("Bloom", state.fxBloom, function(on)
    state.fxBloom = on
    applyPostFX()
    saveSettings()
end, page1)
toggleButton("Color Correction", state.fxCC, function(on)
    state.fxCC = on
    applyPostFX()
    saveSettings()
end, page1)
toggleButton("Sun Rays", state.fxSunRays, function(on)
    state.fxSunRays = on
    applyPostFX()
    saveSettings()
end, page1)
toggleButton("Snow", state.snowEnabled, function(on)
    setSnow(on)
    saveSettings()
end, page1)

sectionLabel("Atmosphere", page1)
numberRow("Atmosphere Density (0-100)", function() return state.atmoDensity end, 0, 100, function(n)
    state.atmoDensity = n
    setAtmosphere(state.skyMode == "Space", state.grayFogEnabled)
end, page1)
numberRow("Atmosphere Haze (0-100)", function() return state.atmoHaze end, 0, 100, function(n)
    state.atmoHaze = n
    setAtmosphere(state.skyMode == "Space", state.grayFogEnabled)
end, page1)
numberRow("Atmosphere Offset (0-100)", function() return state.atmoOffset end, 0, 100, function(n)
    state.atmoOffset = n
    setAtmosphere(state.skyMode == "Space", state.grayFogEnabled)
end, page1)
numberRow("Atmosphere Glare (0-100)", function() return state.atmoGlare end, 0, 100, function(n)
    state.atmoGlare = n
    setAtmosphere(state.skyMode == "Space", state.grayFogEnabled)
end, page1)

-- PAGE 2: Utilities (speed / fov / noclip / anti-afk / fog / quick actions / tp / orbit)
sectionLabel("Movement", page2)
toggleButton("Speed Hack", state.speedEnabled, function(on)
    setSpeedHack(on)
    saveSettings()
end, page2)
numberRow("Speed (16-200)", function() return state.speedValue end, 16, 200, function(n)
    state.speedValue = n
    if state.speedEnabled then
        local h = getHumanoid()
        if h then h.WalkSpeed = n end
    end
end, page2)
toggleButton("Noclip", state.noclip, function(on) setNoclip(on) end, page2)

sectionLabel("Camera / FOV", page2)
toggleButton("FOV", state.fovEnabled, function(on)
    state.fovEnabled = on
    applyFOV()
    saveSettings()
end, page2)
numberRow("FOV (40-120)", function() return state.fovValue end, 40, 120, function(n)
    state.fovValue = n
    applyFOV()
end, page2)
toggleButton("Screen Stretch (FOV x1.35)", state.stretchEnabled, function(on)
    state.stretchEnabled = on
    applyFOV()
    saveSettings()
end, page2)

sectionLabel("Utilities", page2)
toggleButton("Anti-AFK", state.antiAfk, function(on) setAntiAfk(on) end, page2)
toggleButton("Gray Fog", state.grayFogEnabled, function(on) setGrayFog(on) end, page2)

sectionLabel("Quick Actions", page2)
local orbitQuickBtn = makeButton("", page2)

function refreshOrbitQuickBtn()
    orbitQuickBtn.Text = "Orbit Player: " .. (orbitRunning and "ON" or "OFF") .. "  [O]"
    orbitQuickBtn.TextColor3 = orbitRunning and state.uiAccentColor or state.uiTextColor
    local bg = orbitRunning and Color3.fromRGB(30, 55, 35) or state.uiButtonColor
    orbitQuickBtn.BackgroundColor3 = bg
    orbitQuickBtn:SetAttribute("baseColor", bg)
end
refreshOrbitQuickBtn()

orbitQuickBtn.MouseButton1Click:Connect(function()
    if orbitRunning then
        stopOrbit()
    else
        startOrbit(state.orbitTarget or "")
    end
    saveSettings()
end)

-- ===== Players (TP) — вкладка Utilities =====
local _, tpContainer = collapsibleSection("Players (TP)", page2, state.uiPlayersOpen, function(open)
    state.uiPlayersOpen = open
end)

local refreshBtn = makeButton("Refresh List", tpContainer)
local playerListFrame = Instance.new("Frame")
playerListFrame.Size = UDim2.new(1, 0, 0, 0)
playerListFrame.AutomaticSize = Enum.AutomaticSize.Y
playerListFrame.BackgroundTransparency = 1
playerListFrame.LayoutOrder = nextOrder()
playerListFrame.Parent = tpContainer
local plLayout = Instance.new("UIListLayout")
plLayout.Padding = UDim.new(0, 4)
plLayout.SortOrder = Enum.SortOrder.LayoutOrder
plLayout.Parent = playerListFrame

local function refreshPlayerList()
    for _, child in ipairs(playerListFrame:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    for i, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, 0, 0, 34)
            b.BackgroundColor3 = state.uiButtonColor
            b.BorderSizePixel = 0
            b.Text = "TP → " .. p.Name
            b.TextColor3 = state.uiTextColor
            b.Font = Enum.Font.Gotham
            b.TextSize = 14
            b.AutoButtonColor = true
            b.LayoutOrder = i
            b.Parent = playerListFrame
            corner(b, 6)
            b.MouseButton1Click:Connect(function() safe(teleportTo, p) end)
        end
    end
end

refreshBtn.MouseButton1Click:Connect(refreshPlayerList)
safe(refreshPlayerList)
conn(Players.PlayerAdded:Connect(function()
    task.wait(0.2)
    safe(refreshPlayerList)
end))
conn(Players.PlayerRemoving:Connect(function()
    task.wait(0.2)
    safe(refreshPlayerList)
end))

sectionLabel("Server", page3)
local rejoinBtn = makeButton("Rejoin Server", page3)
rejoinBtn.BackgroundColor3 = Color3.fromRGB(50, 40, 40)
rejoinBtn:SetAttribute("baseColor", Color3.fromRGB(50, 40, 40))
rejoinBtn.MouseButton1Click:Connect(rejoinServer)

sectionLabel("UI Customization", page3)
sectionLabel("Menu Background", page3)
colorRow(function(c) state.uiBgColor = c; updateUIColors() end, page3)
sectionLabel("Accent Color", page3)
colorRow(function(c) state.uiAccentColor = c; updateUIColors() end, page3)
sectionLabel("Button Color", page3)
colorRow(function(c) state.uiButtonColor = c; updateUIColors() end, page3)
sectionLabel("Header Color", page3)
colorRow(function(c) state.uiHeaderColor = c; updateUIColors() end, page3)
sectionLabel("Text Color", page3)
colorRow(function(c) state.uiTextColor = c; updateUIColors() end, page3)
numberRow("Window Opacity (40-100)", function() return state.uiOpacity end, 40, 100, function(n)
    state.uiOpacity = n
    updateUIColors()
end, page3)
numberRow("Corner Radius (0-20)", function() return state.uiCorner end, 0, 20, function(n)
    state.uiCorner = n
    updateUIColors()
end, page3)
toggleButton("Glow", state.uiGlow, function(on)
    state.uiGlow = on
    updateUIColors()
end, page3)
toggleButton("Header Gradient", state.uiGradient, function(on)
    state.uiGradient = on
    updateUIColors()
end, page3)
toggleButton("Hover Effect", state.uiHover, function(on)
    state.uiHover = on
end, page3)

-- ===== Сворачиваемая секция Orbit Player (перенесено в Utilities) =====
local _, orbitContainer = collapsibleSection("Orbit Player", page2, state.uiOrbitOpen, function(open)
    state.uiOrbitOpen = open
end)

local targetBox = Instance.new("TextBox")
targetBox.Size = UDim2.new(1, 0, 0, 36)
targetBox.BackgroundColor3 = state.uiButtonColor
targetBox.BorderSizePixel = 0
targetBox.PlaceholderText = "Target player name (пусто = вокруг себя)"
targetBox.Text = state.orbitTarget or ""
targetBox.TextColor3 = state.uiTextColor
targetBox.PlaceholderColor3 = Color3.fromRGB(120, 120, 120)
targetBox.Font = Enum.Font.Gotham
targetBox.TextSize = 14
targetBox.ClearTextOnFocus = false
targetBox.LayoutOrder = nextOrder()
targetBox.Parent = orbitContainer
corner(targetBox, 6)

targetBox.FocusLost:Connect(function()
    state.orbitTarget = targetBox.Text
    saveSettings()
end)

local orbitTargetsFrame = Instance.new("Frame")
orbitTargetsFrame.Size = UDim2.new(1, 0, 0, 0)
orbitTargetsFrame.AutomaticSize = Enum.AutomaticSize.Y
orbitTargetsFrame.BackgroundTransparency = 1
orbitTargetsFrame.LayoutOrder = nextOrder()
orbitTargetsFrame.Parent = orbitContainer
local otLayout = Instance.new("UIListLayout")
otLayout.Padding = UDim.new(0, 4)
otLayout.SortOrder = Enum.SortOrder.LayoutOrder
otLayout.Parent = orbitTargetsFrame

local function refreshOrbitTargets()
    for _, child in ipairs(orbitTargetsFrame:GetChildren()) do
        if child:IsA("TextButton") then child:Destroy() end
    end
    local sel = (state.orbitTarget or ""):lower()
    for i, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer then
            local isSel = (p.Name:lower() == sel)
            local b = Instance.new("TextButton")
            b.Size = UDim2.new(1, 0, 0, 32)
            b.BackgroundColor3 = isSel and Color3.fromRGB(30, 60, 40) or state.uiButtonColor
            b.BorderSizePixel = 0
            b.Text = (isSel and "★ " or "○ ") .. p.Name
            b.TextColor3 = isSel and state.uiAccentColor or state.uiTextColor
            b.Font = Enum.Font.Gotham
            b.TextSize = 14
            b.AutoButtonColor = true
            b.LayoutOrder = i
            b.Parent = orbitTargetsFrame
            corner(b, 6)
            b.MouseButton1Click:Connect(function()
                state.orbitTarget = p.Name
                targetBox.Text = p.Name
                saveSettings()
                refreshOrbitTargets()
                if orbitRunning then startOrbit(p.Name) end
            end)
        end
    end
end

local orbitBtn = makeButton("", orbitContainer)

function refreshOrbitBtn()
    orbitBtn.Text = "Orbit: " .. (orbitRunning and "ON" or "OFF")
    orbitBtn.TextColor3 = orbitRunning and state.uiAccentColor or state.uiTextColor
end
refreshOrbitBtn()

orbitBtn.MouseButton1Click:Connect(function()
    if orbitRunning then
        stopOrbit()
    else
        startOrbit(state.orbitTarget or "")
    end
    saveSettings()
end)

local quickOrbitBtn = makeButton("Quick Orbit → Nearest", orbitContainer)
quickOrbitBtn.BackgroundColor3 = Color3.fromRGB(40, 50, 40)
quickOrbitBtn:SetAttribute("baseColor", Color3.fromRGB(40, 50, 40))
quickOrbitBtn.MouseButton1Click:Connect(function()
    local myChar = LocalPlayer.Character
    if not myChar or not myChar:FindFirstChild("HumanoidRootPart") then return end
    local myPos = myChar.HumanoidRootPart.Position
    local nearest, nearestDist = nil, math.huge
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= LocalPlayer and p.Character and p.Character:FindFirstChild("HumanoidRootPart") then
            local d = (p.Character.HumanoidRootPart.Position - myPos).Magnitude
            if d < nearestDist then nearest, nearestDist = p, d end
        end
    end
    if nearest then
        targetBox.Text = nearest.Name
        state.orbitTarget = nearest.Name
        startOrbit(nearest.Name)
        refreshOrbitTargets()
        saveSettings()
    end
end)

local speedLbl = Instance.new("TextLabel")
speedLbl.Size = UDim2.new(1, 0, 0, 16)
speedLbl.BackgroundTransparency = 1
speedLbl.Text = "Speed (0.5-20)"
speedLbl.TextColor3 = state.uiAccentColor
speedLbl.Font = Enum.Font.Gotham
speedLbl.TextSize = 12
speedLbl.TextXAlignment = Enum.TextXAlignment.Left
speedLbl.LayoutOrder = nextOrder()
speedLbl.Parent = orbitContainer

local speedBox = Instance.new("TextBox")
speedBox.Size = UDim2.new(1, 0, 0, 34)
speedBox.BackgroundColor3 = state.uiButtonColor
speedBox.BorderSizePixel = 0
speedBox.Text = tostring(state.orbitSpeed)
speedBox.TextColor3 = state.uiTextColor
speedBox.Font = Enum.Font.Gotham
speedBox.TextSize = 15
speedBox.LayoutOrder = nextOrder()
speedBox.Parent = orbitContainer
corner(speedBox, 6)
speedBox.FocusLost:Connect(function()
    local n = tonumber(speedBox.Text)
    if n and n >= 0.5 and n <= 20 then
        state.orbitSpeed = n
    else
        speedBox.Text = tostring(state.orbitSpeed)
    end
    saveSettings()
end)

local radiusLbl = Instance.new("TextLabel")
radiusLbl.Size = UDim2.new(1, 0, 0, 16)
radiusLbl.BackgroundTransparency = 1
radiusLbl.Text = "Radius (2-20)"
radiusLbl.TextColor3 = state.uiAccentColor
radiusLbl.Font = Enum.Font.Gotham
radiusLbl.TextSize = 12
radiusLbl.TextXAlignment = Enum.TextXAlignment.Left
radiusLbl.LayoutOrder = nextOrder()
radiusLbl.Parent = orbitContainer

local radiusBox = Instance.new("TextBox")
radiusBox.Size = UDim2.new(1, 0, 0, 34)
radiusBox.BackgroundColor3 = state.uiButtonColor
radiusBox.BorderSizePixel = 0
radiusBox.Text = tostring(state.orbitRadius)
radiusBox.TextColor3 = state.uiTextColor
radiusBox.Font = Enum.Font.Gotham
radiusBox.TextSize = 15
radiusBox.LayoutOrder = nextOrder()
radiusBox.Parent = orbitContainer
corner(radiusBox, 6)
radiusBox.FocusLost:Connect(function()
    local n = tonumber(radiusBox.Text)
    if n and n >= 2 and n <= 20 then
        state.orbitRadius = n
    else
        radiusBox.Text = tostring(state.orbitRadius)
    end
    saveSettings()
end)

safe(refreshOrbitTargets)
conn(Players.PlayerAdded:Connect(function()
    task.wait(0.2)
    safe(refreshOrbitTargets)
end))
conn(Players.PlayerRemoving:Connect(function()
    task.wait(0.2)
    safe(refreshOrbitTargets)
end))

sectionLabel("Settings", page3)
local resetBtn = makeButton("Reset Settings", page3)
resetBtn.BackgroundColor3 = Color3.fromRGB(50, 30, 30)
resetBtn:SetAttribute("baseColor", Color3.fromRGB(50, 30, 30))
resetBtn.TextColor3 = Color3.fromRGB(255, 150, 150)
resetBtn.MouseButton1Click:Connect(function()
    state = {}
    for k, v in pairs(defaultState) do state[k] = v end
    saveSettingsNow()
    destroyAll()
    warn("[VoidPulse] настройки сброшены, GUI закрыт. Запусти скрипт заново.")
end)

-- ================== INIT ==================
updateTabs()

task.spawn(function()
    task.wait(1)
    if state.espEnabled then refreshESP() end
    if state.haloEnabled and LocalPlayer.Character then safe(createHalo, LocalPlayer.Character) end
    if state.spiralEnabled and LocalPlayer.Character then safe(createSpiral, LocalPlayer.Character) end
    if state.sticksEnabled and LocalPlayer.Character then safe(createSticks, LocalPlayer.Character) end
    if state.hSticksEnabled and LocalPlayer.Character then safe(createHSticks, LocalPlayer.Character) end
    if state.pulseEnabled and LocalPlayer.Character then safe(createPulse, LocalPlayer.Character) end
    if state.snowEnabled then setSnow(true) end
    if state.noclip then setNoclip(true) end
    if state.speedEnabled then setSpeedHack(true) end
    if state.fovEnabled or state.stretchEnabled then applyFOV() end
    if state.antiAfk then setAntiAfk(true) end
    if state.skyMode then safe(applySky, state.skyMode) end
    updateUIColors()
end)

-- ================== K + O + Drag ==================
conn(UIS.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.K then
        main.Visible = not main.Visible
    end
    if input.KeyCode == Enum.KeyCode.O then
        if orbitRunning then
            stopOrbit()
        else
            startOrbit(state.orbitTarget or "")
        end
        saveSettings()
    end
end))

local dragging, dragStart, startPos
header.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = main.Position
    end
end)
conn(UIS.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        main.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end))
conn(UIS.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end))

-- ================== CLEANUP ==================
destroyAll = function()
    for i = 1, #conns do
        pcall(function() conns[i]:Disconnect() end)
    end
    conns = {}

    pcall(destroyHalo)
    pcall(destroySpiral)
    pcall(destroySticks)
    pcall(destroyHSticks)
    pcall(destroyPulse)
    if setSnow then pcall(setSnow, false) end
    pcall(clearESP)

    if orbitConn then orbitConn:Disconnect(); orbitConn = nil end
    if noclipConn then noclipConn:Disconnect(); noclipConn = nil end
    if noclipChildConn then noclipChildConn:Disconnect(); noclipChildConn = nil end
    for p in pairs(noclipSaved) do
        if p.Parent then p.CanCollide = true end
    end
    noclipSaved = {}
    if speedConn then speedConn:Disconnect(); speedConn = nil end
    local cam = workspace.CurrentCamera
    if cam then cam.FieldOfView = FOV_DEFAULT end
    if antiAfkThread then
        state.antiAfk = false
        pcall(task.cancel, antiAfkThread)
        antiAfkThread = nil
    end

    Lighting.ClockTime = LIGHT0.clock
    Lighting.Brightness = LIGHT0.brightness
    Lighting.Ambient = LIGHT0.ambient
    Lighting.OutdoorAmbient = LIGHT0.outdoor
    Lighting.EnvironmentDiffuseScale = LIGHT0.diffuse
    Lighting.EnvironmentSpecularScale = LIGHT0.specular

    for _, n in ipairs({ "UtilityAtmosphere", "UtilitySky", "UtilityColorCorrection", "UtilityBloom", "UtilityGrayFog", "UtilitySunRays" }) do
        local o = Lighting:FindFirstChild(n)
        if o then o:Destroy() end
    end

    if gui then gui:Destroy() end
    if GENV.VoidPulse then GENV.VoidPulse = nil end
end

GENV.VoidPulse = { destroy = destroyAll }
