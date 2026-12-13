GarageAdmin = {}

local resource = GetCurrentResourceName()
local boss = 'forge-boss'
local garageListCommand = GarageBridge.locale('command.admin.garagelist')
local garageListAce = 'command.' .. garageListCommand
local adminAces = { 'group.admin', 'admin', 'god', 'command.garagelist' }
local commandAccess = {}
local operations = {}
local drafts = {}

function GarageAdmin.canAccess(source)
    if source == 0 then return true end
    for _, ace in ipairs(adminAces) do
        if IsPlayerAceAllowed(source, ace) then return true end
    end
    local hasPermission = pr_lib.framework and pr_lib.framework.HasPermission
    if type(hasPermission) ~= 'function' then return false end
    local ok, allowed = pcall(hasPermission, source, { 'god', 'admin' })
    return ok and allowed == true
end

function GarageAdmin.addCommand(name, options, run)
    local ace = 'command.' .. name
    local function allowed(source)
        return source == 0 or IsPlayerAceAllowed(source, ace)
            or (ace ~= ace:lower() and IsPlayerAceAllowed(source, ace:lower()))
            or IsPlayerAceAllowed(source, 'group.admin')
            or (ace == garageListAce and GarageAdmin.canAccess(source))
    end
    options.restricted = 'group.admin'
    options.canAccess = allowed
    options.suggestionAccess = allowed
    commandAccess[name] = allowed
    return GarageBridge.addCommand(name, options, function(source, ...)
        if allowed(source) then return run(source, ...) end
    end)
end

local function refreshSuggestions(player)
    if not player or player <= 0 then return end
    pr_lib.addCommand.sendSuggestions(player)
    for command, allowed in pairs(commandAccess) do
        if not allowed(player) then
            pr_lib.triggerClientEvent('chat:removeSuggestion', player, '/' .. command)
        end
    end
end

RegisterNetEvent('chat:init', function()
    local player = tonumber(source)
    SetTimeout(0, function() refreshSuggestions(player) end)
end)

function GarageAdmin.callback(name, handler, denied, audit)
    operations[name] = { handler = handler, audit = audit }
    GarageBridge.callback.register(name, function(source, ...)
        if not GarageAdmin.canAccess(source) then return denied() end
        return handler(source, nil, ...)
    end)
end

local function audit(source, detail)
    local ok, recorded = pcall(function()
        return exports[boss]:RecordContextMutation(source, resource, detail)
    end)
    if not ok or not recorded then
        print(('[%s] Não foi possível registrar no Forge Boss: %s'):format(resource, detail))
    end
end

local function checkSession(source, token)
    if type(token) ~= 'number' or GetResourceState(boss) ~= 'started' then return false end
    local ok, allowed = pcall(function()
        return exports[boss]:CheckContextSession(source, resource, token)
    end)
    return ok and allowed == true
end

GarageBridge.callback.register('forge_garage:admin:canOpen', function(source)
    return GarageAdmin.canAccess(source) or IsPlayerAceAllowed(source, garageListAce)
end)

GarageBridge.callback.register('forge_garage:admin:boss', function(source, token, operation, ...)
    local function allowed() return checkSession(source, token) end
    if not allowed() then
        return { success = false, reason = 'permission_denied', message = 'Sessão administrativa indisponível.' }
    end

    if operation == 'load' then
        drafts[source] = { token = token, version = json.encode(GarageZone) }
        return { success = true, garages = GarageZone }
    end

    local function current()
        local draft = drafts[source]
        return draft and draft.token == token and draft.version == json.encode(GarageZone) and allowed()
    end

    if operation == 'save' then
        local data, section = ...
        if not current() then
            return { success = false, message = 'As garagens foram alteradas. Reabra o plugin antes de editar novamente.' }
        end
        if type(data) ~= 'table' then
            return { success = false, message = 'Configuração de garagens inválida.' }
        end
        for name, garage in pairs(data) do
            if type(name) ~= 'string' or type(garage) ~= 'table' then
                return { success = false, message = 'Configuração de garagens inválida.' }
            end
        end
        local checked, valid, reason = pcall(Parking.validateConfig, data)
        if not checked or not valid then
            return { success = false, message = reason or 'Configuração de parquímetro inválida.' }
        end
        local encoded, content = pcall(json.encode, data)
        if not encoded or not SaveResourceFile(resource, 'data/garages.json', content, -1) then
            return { success = false, message = 'Não foi possível gravar a configuração das garagens.' }
        end
        GarageZone = data
        drafts[source].version = content
        TriggerClientEvent('forge_garage:client:syncConfig', -1, GarageZone)
        local label = type(section) == 'string' and section:gsub('%c', ' '):sub(1, 120) or ''
        audit(source, label ~= '' and ('Configuração de garagens salva · %s'):format(label) or 'Configuração de garagens salva')
        return { success = true }
    end

    local route = operations[operation]
    if route then
        local result
        if operation == 'forge_garage:visual:configure' then
            local name, manager = ...
            -- The residential lookup can yield before the original handler persists.
            result = route.handler(source, current, name, manager)
            if result.success then drafts[source].version = json.encode(GarageZone) end
        else
            result = route.handler(source, nil, ...)
        end
        if route.audit and result and result.success then audit(source, route.audit(result, ...)) end
        return result
    end
    return { success = false, reason = 'invalid_operation' }
end)

AddEventHandler('playerDropped', function() drafts[source] = nil end)

local connected = false
local function registerPlugin()
    if connected or GetResourceState(boss) ~= 'started' or GetResourceState(resource) ~= 'started' then return end
    local ok, registered, reason = pcall(function()
        return exports[boss]:RegisterPlugin({
            id = resource,
            label = 'Forge Garage',
            description = 'Administre garagens, vagas, interiores e veículos armazenados.',
            icon = 'bi-car-front',
            category = 'veiculos',
            categoryLabel = 'Veículos',
            requiredPerms = adminAces,
            context = { handler = 'ForgeBossContext' },
        })
    end)
    connected = ok and registered == true
    if not connected then
        print(('[%s] Plugin do Forge Boss indisponível: %s'):format(resource, tostring(reason or registered)))
    end
end

AddEventHandler('forge-boss:server:pluginsReady', registerPlugin)
AddEventHandler('onServerResourceStart', function(name)
    if name == resource or name == boss then registerPlugin() end
    if name ~= resource then return end
    for _, player in ipairs(GetPlayers()) do refreshSuggestions(tonumber(player)) end
end)
AddEventHandler('onResourceStop', function(name)
    if name == boss then
        connected = false
        drafts = {}
    end
end)
