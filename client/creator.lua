local admin = GarageAdminMenu
local spawnPoint = GarageBridge.loadModule('modules.spawnpoint')
local pedcreator = GarageBridge.loadModule('modules.pedcreator')

local listGarage
local garageParentMenu
local garageParentResource

local function buildGarageZone(points, bounds)
    if type(points) ~= 'table' or #points < 3 then return end

    local zonePoints = {}
    for index = 1, #points do
        local point = points[index]
        zonePoints[index] = vec3(point.x, point.y, point.z)
    end

    local minimumZ, maximumZ = math.huge, -math.huge
    for index = 1, #zonePoints do
        minimumZ = math.min(minimumZ, zonePoints[index].z)
        maximumZ = math.max(maximumZ, zonePoints[index].z)
    end

    local thickness = tonumber(bounds and bounds.thickness) or 4.0
    local minZ = tonumber(bounds and bounds.minZ) or (minimumZ - thickness * 0.5)
    local maxZ = tonumber(bounds and bounds.maxZ) or (maximumZ + thickness * 0.5)
    if minZ > maxZ then minZ, maxZ = maxZ, minZ end

    return {
        points = zonePoints,
        minZ = minZ,
        maxZ = maxZ,
        thickness = maxZ - minZ,
    }
end

local function returnToContext(contextId)
    if contextId then admin.showContext(contextId) end
end

local function blipInput(impound, gLabel)
    while true do
        local input = admin.inputDialog('BLIP', {
            { type = 'number', label = GarageBridge.locale("input.admin.creator_bliptype"), required = true, default = impound and 68 or 357},
            { type = 'number', label = GarageBridge.locale("input.admin.creator_blipcolor"), required = true, default = 3},
            { type = 'input', label = GarageBridge.locale("input.admin.creator_bliplabel"), required = true, default = gLabel },
        })
        if not input then return end
        if not utils.string.isEmpty(input[3]) then
            return { type = input[1], color = input[2], label = input[3] }
        end
    end
end

--- Create garage input
local function createGarage ()
    local started = admin.tool(function(done)
        return pr_lib.devtools.drawPolyzone3D({
            minPoints = 3,
            wallHeight = 4.0,
            freezePlayer = true,
        }, done)
    end, function(points, bounds)
        local zones = buildGarageZone(points, bounds)
        if not zones then
            listGarage()
            return
        end

            local input = admin.inputDialog('RHD GARAGE (Creator)', {
                { type = 'input', label = GarageBridge.locale("input.admin.creator_labelgarage"), placeholder = 'Alta Garage', required = true },
                { type = 'multi-select', label = GarageBridge.locale("input.admin.creator_typevehicle"), options = {
                    {value = "car", label = "Carros"},
                    {value = "boat", label = "Barcos"},
                    {value = "helicopter", label = "Helicóptero"},
                    {value = "planes", label = "Aviões"},
                    {value = "motorcycle", label = "Motocicleta"},
                    {value = "cycles", label = "Bicicleta"},
                }, required = true},
                { type = 'checkbox', label = "Use Blip", disabled = true},
                { type = 'checkbox', label = "Garagem de Apreensão"},
                { type = 'checkbox', label = "Garagem de Carros Compartilhados"},
                { type = 'checkbox', label = "Garagem com Vagas"},
                { type = 'checkbox', label = "Persistir Veículos Estacionados"},
                { type = 'select', label = "Abrir garagem", options = {
                    { value = "radial",     label = "Usando Radial Menu" },
                    { value = "keypressed", label = "Usando Tecla E" },
                    { value = "targetped",  label = "Usando NPC com Target" }
                }, required = false},
            })
            if input then
                local tPed = input[8] == 'targetped'
                local Impound = not input[5] and input[4] or false
                local label = input[1]
                local gtype = input[2]
                local blip = input[3] and blipInput(Impound, label) or nil
                local shared = input[5]
                local sp = input[6] and admin.world(spawnPoint.create, zones, false, nil, gtype) or nil ---@type table<string, vector3[]|string[]>
                local persist = input[7]
                local interact = tPed and admin.world(pedcreator.start, zones) or input[8]

                if tPed and not sp then
                    Wait(1000)
                    sp = admin.world(spawnPoint.create, zones, true, nil, gtype) or nil ---@type table<string, vector3[]|string[]>
                end

                admin.zones()[label] = {
                    type = gtype,
                    blip = blip,
                    zones = zones,
                    impound = Impound,
                    shared = shared,
                    persist = persist,
                    spawnPoint = sp and sp.c or sp,
                    spawnPointVehicle = sp and sp.v or sp,
                    interaction = interact
                }
                
                if not admin.save() then return end
                admin.notify(GarageBridge.locale("notify.admin.success_create", label:upper()), "success")
            end
        end)

    if not started then
        listGarage()
    end
end

local function notifyPersistentOpeningIgnored()
    admin.notify("Garagens IPL ou com persistencia ignoram o modo de abertura. A gestao acontece pela persistencia dos veiculos estacionados.", "inform", 9000)
end

local function getIplBucket(label)
    return 200000 + math.abs(GetHashKey(label) % 50000)
end

local function formatIplName(ipl)
    if type(ipl) == "table" then
        return table.concat(ipl, ", ")
    end

    return ipl or "N/A"
end

local function normalizeIplList(ipl)
    local list = {}
    local added = {}
    local selectedExclusiveGroups = {}

    local function addIpl(iplName)
        if not iplName or added[iplName] then return end

        for groupIndex = 1, #(Config.ExclusiveGarageIplGroups or {}) do
            local group = Config.ExclusiveGarageIplGroups[groupIndex]
            for memberIndex = 1, #group do
                if group[memberIndex] == iplName then
                    if selectedExclusiveGroups[groupIndex] then
                        return
                    end

                    selectedExclusiveGroups[groupIndex] = iplName
                    break
                end
            end
        end

        added[iplName] = true
        list[#list + 1] = iplName
    end

    if type(ipl) == "table" then
        for i = 1, #ipl do
            addIpl(ipl[i])
        end
    elseif ipl then
        addIpl(ipl)
    end

    return list
end

local function waitForIplState(iplNames, active)
    local deadline = GetGameTimer() + 5000

    repeat
        local ready = true
        for i = 1, #iplNames do
            if IsIplActive(iplNames[i]) ~= active then
                ready = false
                break
            end
        end

        if ready then return true end
        Wait(0)
    until GetGameTimer() >= deadline

    return false
end

local function setGarageIplDefaults(iplName, active)
    local defaults = Config.GarageIplDefaults and Config.GarageIplDefaults[iplName]
    if not defaults or not defaults.interiorId then return end

    if active then
        PinInteriorInMemory(defaults.interiorId)
        LoadInterior(defaults.interiorId)
    end

    for i = 1, #(defaults.entitySets or {}) do
        local entitySet = defaults.entitySets[i]
        if active then
            if not IsInteriorEntitySetActive(defaults.interiorId, entitySet) then
                ActivateInteriorEntitySet(defaults.interiorId, entitySet)
            end
        elseif IsInteriorEntitySetActive(defaults.interiorId, entitySet) then
            DeactivateInteriorEntitySet(defaults.interiorId, entitySet)
        end
    end

    RefreshInterior(defaults.interiorId)
    if not active then
        UnpinInterior(defaults.interiorId)
    end
end

local function collectKnownCreatorIpls()
    local known = {}

    for i = 1, #(Config.GarageIplCleanup or {}) do
        known[Config.GarageIplCleanup[i]] = true
    end

    for i = 1, #(Config.GarageIpls or {}) do
        local model = Config.GarageIpls[i] and Config.GarageIpls[i].ipl
        local list = normalizeIplList(model)
        for j = 1, #list do
            known[list[j]] = true
        end
    end

    for _, garage in pairs(admin.zones() or {}) do
        local model = garage and garage.ipl and garage.ipl.model
        local list = normalizeIplList(model)
        for j = 1, #list do
            known[list[j]] = true
        end
    end

    return known
end

local function unloadKnownCreatorIpls(exceptIpls)
    local known = collectKnownCreatorIpls()
    local removed = {}

    for iplName, _ in pairs(known) do
        if not exceptIpls or not exceptIpls[iplName] then
            setGarageIplDefaults(iplName, false)
            RemoveIpl(iplName)
            removed[#removed + 1] = iplName
        end
    end

    if #removed > 0 and not waitForIplState(removed, false) then
        print("[forge-garage] timeout while disabling garage IPL previews")
    end
end

local function requestGarageIpl(ipl)
    local nextIpls = {}

    local list = normalizeIplList(ipl)
    for i = 1, #list do
        nextIpls[list[i]] = true
    end

    unloadKnownCreatorIpls(nextIpls)

    for iplName, _ in pairs(nextIpls) do
        RequestIpl(iplName)
    end

    Wait(100)

    for iplName, _ in pairs(nextIpls) do
        setGarageIplDefaults(iplName, true)
    end

    return true
end

local function prepareGarageIpl(ipl, coords)
    if gzf and type(gzf.prepareIpl) == "function" then
        return gzf.prepareIpl(ipl)
    end

    return requestGarageIpl(ipl)
end

local function unloadGarageIpl()
    if gzf and type(gzf.unloadIpl) == "function" then
        gzf.unloadIpl()
        return
    end

    unloadKnownCreatorIpls()
end

local function getGarageIplByIndex(index)
    index = tonumber(index)
    return index and Config.GarageIpls and Config.GarageIpls[index] or nil
end

local function currentSafetyEntry()
    local entity = GarageBridge.cache.vehicle and GarageBridge.cache.vehicle ~= 0 and GarageBridge.cache.vehicle or GarageBridge.cache.ped
    local coords = GetEntityCoords(entity)
    return vec4(coords.x, coords.y, coords.z, GetEntityHeading(entity))
end

local function createGarageIpl()
    local input = admin.inputDialog('RHD GARAGE (Creator)', {
        { type = 'input', label = GarageBridge.locale("input.admin.creator_labelgarage"), placeholder = 'Alta Garage', required = true },
        { type = 'multi-select', label = GarageBridge.locale("input.admin.creator_typevehicle"), options = {
            {value = "car", label = "Carros"},
            {value = "boat", label = "Barcos"},
            {value = "helicopter", label = "Helicoptero"},
            {value = "planes", label = "Avioes"},
            {value = "motorcycle", label = "Motocicleta"},
            {value = "cycles", label = "Bicicleta"},
        }, required = true},
        { type = 'checkbox', label = "Use Blip", disabled = true},
        { type = 'checkbox', label = "Garagem de Apreensao"},
        { type = 'checkbox', label = "Garagem de Carros Compartilhados"},
        { type = 'checkbox', label = "Garagem com Vagas"},
        { type = 'checkbox', label = "Persistir Veiculos Estacionados"},
        { type = 'checkbox', label = "Usar modelo IPL"},
        { type = 'select', label = "Abrir garagem", options = {
            { value = "radial",     label = "Usando Radial Menu" },
            { value = "keypressed", label = "Usando Tecla E" },
            { value = "targetped",  label = "Usando NPC com Target" }
        }, required = false},
        { type = 'checkbox', label = "Cobrar estacionamento por parquimetro (requer persistencia)" },
    })

    if not input then
        listGarage()
        return
    end

    local label = input[1]
    local gtype = input[2]
    local impound = not input[5] and input[4] or false
    local shared = input[5]
    local useIpl = input[8] and true or false
    local persist = useIpl and true or input[7]
    local metered = input[10] == true
    if metered and not persist then
        admin.notify('Parquimetros exigem persistencia.', 'error')
        listGarage()
        return
    end
    local blip = input[3] and blipInput(impound, label) or nil

    if useIpl or persist then
        notifyPersistentOpeningIgnored()
    end

    if useIpl then
        local safetyEntry = currentSafetyEntry()
        admin.zones()[label] = {
            type = gtype,
            blip = blip,
            impound = impound,
            shared = shared,
            persist = true,
            ipl = {
                enabled = true,
                model = nil,
                bucket = getIplBucket(label),
                entry = safetyEntry,
                exit = nil,
                entries = {
                    {
                        label = "Entrada Principal de Seguranca",
                        coords = safetyEntry,
                        mode = "both"
                    }
                },
                floors = {},
                parkingSpots = {},
                allowVehicle = true
            }
        }

        if metered then
            admin.zones()[label].parking = { enabled = false, requested = true, meters = {} }
            admin.notify('Configure a cobranca e escolha usar parquimetros do mapa ou posicionar pontos de pagamento.', 'info', 9000)
        end
        if not admin.save() then return end
        admin.notify(GarageBridge.locale("notify.admin.success_create", label:upper()), "success")
        admin.notify("Entrada principal de seguranca criada na sua posicao atual.", "inform", 8000)
        listGarage()
        return
    end

    local started = admin.tool(function(done)
        return pr_lib.devtools.drawPolyzone3D({
            minPoints = 3,
            wallHeight = 4.0,
            freezePlayer = true,
        }, done)
    end, function(points, bounds)
            local createdZone = buildGarageZone(points, bounds)
            if not createdZone then
                listGarage()
                return
            end

            local tPed = not persist and input[9] == 'targetped'
            local sp = (input[6] or metered) and admin.world(spawnPoint.create, createdZone, true, nil, gtype) or nil ---@type table<string, vector3[]|string[]>
            local interact = not persist and (tPed and admin.world(pedcreator.start, createdZone) or input[9]) or nil

            if tPed and not sp then
                Wait(1000)
                sp = admin.world(spawnPoint.create, createdZone, true, nil, gtype) or nil ---@type table<string, vector3[]|string[]>
            end

            admin.zones()[label] = {
                type = gtype,
                blip = blip,
                zones = createdZone,
                impound = impound,
                shared = shared,
                persist = persist,
                spawnPoint = sp and sp.c or sp,
                spawnPointVehicle = sp and sp.v or sp,
                interaction = interact
            }

            if metered then
                admin.zones()[label].parking = { enabled = false, requested = true, meters = {} }
                GarageParkingEditor.configure(label, admin)
            end
            if not admin.save() then return end
            admin.notify(GarageBridge.locale("notify.admin.success_create", label:upper()), "success")
            listGarage()
        end)

    if not started then
        listGarage()
    end
end

local propertyGarageCreatorBusy = false

local propertyVehicleTypeOptions = {
    { value = "car", label = "Carros" },
    { value = "motorcycle", label = "Motocicletas" },
    { value = "cycles", label = "Bicicletas" },
    { value = "boat", label = "Barcos" },
    { value = "helicopter", label = "Helicopteros" },
    { value = "planes", label = "Avioes" },
}

local function finishPropertyGarageCreation(callback, result)
    propertyGarageCreatorBusy = false
    print(('[forge-garage][property] editor finalizado (code=%s, success=%s).'):format(tostring(result and result.code), tostring(result and result.success)))

    if type(callback) == "function" then
        local ok, callbackError = pcall(callback, result)
        if not ok then
            GarageBridge.print.error(("createPropertyGarage callback: %s"):format(tostring(callbackError)))
        end
    end

    TriggerEvent("forge_garage:client:propertyGarageCreated", result)
end

local function propertyGarageResult(success, code, message, extra)
    local result = extra or {}
    result.success = success
    result.code = code
    result.message = message
    return result
end

--- Abre o criador interativo de uma garagem publica vinculada a um imovel.
---@param options table
---@param callback? fun(result: table)
---@return boolean started
local function createPropertyGarage(options, callback)
    if propertyGarageCreatorBusy then
        local result = propertyGarageResult(false, "busy", "Ja existe uma garagem sendo criada.")
        if type(callback) == "function" then callback(result) end
        return false
    end

    if type(options) ~= "table" or options.propertyId == nil then
        local result = propertyGarageResult(false, "invalid_options", "propertyId e obrigatorio.")
        if type(callback) == "function" then callback(result) end
        return false
    end

    local propertyId = tostring(options.propertyId)
    local invokingResource = GetInvokingResource() or GetCurrentResourceName()
    local preflight = GarageBridge.callback.await(
        "forge_garage:cb_server:canCreatePropertyGarage",
        false,
        propertyId
    )

    if not preflight or not preflight.success then
        local result = preflight or propertyGarageResult(false, "preflight_failed", "Nao foi possivel validar a criacao.")
        utils.notify(result.message, "error", 8000)
        if type(callback) == "function" then callback(result) end
        return false
    end

    propertyGarageCreatorBusy = true

    local defaultTypes = type(options.vehicleTypes) == "table" and options.vehicleTypes or {
        "car",
        "motorcycle",
        "cycles",
    }
    local defaultMode = options.persist and "persistent" or "menu"
    local defaultInteraction = options.interaction == "radial" and "radial" or "keypressed"
    local input = pr_lib.inputDialog("Criar garagem publica", {
        {
            type = "input",
            label = "Nome da garagem",
            description = "Nome exibido no menu e salvo nos veiculos.",
            required = true,
            default = options.label or ("Garagem " .. propertyId),
        },
        {
            type = "multi-select",
            label = "Tipos de veiculo",
            required = true,
            options = propertyVehicleTypeOptions,
            default = defaultTypes,
        },
        {
            type = "select",
            label = "Tipo de garagem",
            required = true,
            default = defaultMode,
            options = {
                { value = "menu", label = "Garagem publica com menu" },
                { value = "persistent", label = "Garagem publica com persistencia" },
            },
        },
        {
            type = "checkbox",
            label = "Posicionar vagas com veiculos de referencia",
            checked = options.positionVehicles ~= false,
        },
        {
            type = "select",
            label = "Abertura da garagem com menu",
            required = true,
            default = defaultInteraction,
            options = {
                { value = "keypressed", label = "Tecla E" },
                { value = "radial", label = "Menu radial" },
            },
        },
    })

    if not input then
        finishPropertyGarageCreation(callback, propertyGarageResult(false, "cancelled", "Criacao cancelada.", {
            cancelled = true,
            stage = "configuration",
        }))
        return false
    end

    local label = input[1]
    local vehicleTypes = input[2]
    local persist = input[3] == "persistent"
    local positionVehicles = input[4] == true
    local interaction = persist and nil or input[5]
    local wallHeight = math.max(1.0, math.min(20.0, tonumber(options.wallHeight) or 4.0))

    local started = pr_lib.devtools.drawPolyzone3D({
        minPoints = 3,
        wallHeight = wallHeight,
        freezePlayer = true,
    }, function(points, bounds)
        local zone = buildGarageZone(points, bounds)
        if not zone then
            finishPropertyGarageCreation(callback, propertyGarageResult(false, "cancelled", "Demarcacao cancelada.", {
                cancelled = true,
                stage = "polyzone",
            }))
            return
        end

        local spots = nil
        if positionVehicles then
            spots = spawnPoint.create(zone, true, nil, vehicleTypes)
            if not spots then
                finishPropertyGarageCreation(callback, propertyGarageResult(false, "cancelled", "Posicionamento das vagas cancelado.", {
                    cancelled = true,
                    stage = "spawn_points",
                }))
                return
            end
        end

        local garage = {
            type = vehicleTypes,
            zones = zone,
            impound = false,
            shared = false,
            persist = persist,
            spawnPoint = spots and spots.c or nil,
            spawnPointVehicle = spots and spots.v or nil,
            interaction = interaction,
        }

        if options.deferSave == true then
            finishPropertyGarageCreation(callback, propertyGarageResult(true, "prepared", "Garagem configurada; finalize o cadastro do imovel para salvar.", {
                deferred = true,
                draft = {
                    label = label,
                    garage = garage,
                },
            }))
            return
        end

        local response = GarageBridge.callback.await(
            "forge_garage:cb_server:createPropertyGarage",
            false,
            {
                propertyId = propertyId,
                label = label,
                invokingResource = invokingResource,
                garage = garage,
            }
        )

        if response and response.success then
            utils.notify(response.message, "success", 8000)
        else
            response = response or propertyGarageResult(false, "save_failed", "Nao foi possivel salvar a garagem.")
            utils.notify(response.message, "error", 8000)
        end

        finishPropertyGarageCreation(callback, response)
    end)

    if not started then
        finishPropertyGarageCreation(callback, propertyGarageResult(false, "editor_busy", "O editor de PolyZone esta ocupado."))
        return false
    end

    return true
end

exports("createPropertyGarage", createPropertyGarage)

local function serializePropertyGarageVector(value, includeHeading)
    local valueType = type(value)
    if valueType ~= "table" and valueType ~= "vector3" and valueType ~= "vector4" then return end

    local x = tonumber(value.x or value[1])
    local y = tonumber(value.y or value[2])
    local z = tonumber(value.z or value[3])
    if not x or not y or not z then return end

    local result = { x = x, y = y, z = z }
    if includeHeading then
        result.w = tonumber(value.w or value[4]) or 0.0
    end
    return result
end

local function serializePropertyGarageDraft(draft)
    local source = draft and draft.garage
    local zones = source and source.zones
    if type(source) ~= "table" or type(zones) ~= "table" or type(zones.points) ~= "table" then
        return nil, "A PolyZone do rascunho e invalida."
    end

    local points = {}
    for index = 1, #zones.points do
        local point = serializePropertyGarageVector(zones.points[index], false)
        if not point then
            return nil, ("Ponto %d da PolyZone foi perdido no rascunho."):format(index)
        end
        points[index] = point
    end

    local spawnPoints = nil
    if source.spawnPoint ~= nil then
        spawnPoints = {}
        for index = 1, #source.spawnPoint do
            local point = serializePropertyGarageVector(source.spawnPoint[index], true)
            if not point then
                return nil, ("Vaga %d foi perdida no rascunho."):format(index)
            end
            spawnPoints[index] = point
        end
    end

    local vehicleTypes = {}
    for index = 1, #(source.type or {}) do
        vehicleTypes[index] = source.type[index]
    end

    local spawnModels = nil
    if type(source.spawnPointVehicle) == "table" then
        spawnModels = {}
        for index = 1, #source.spawnPointVehicle do
            spawnModels[index] = source.spawnPointVehicle[index]
        end
    end

    return {
        type = vehicleTypes,
        zones = {
            points = points,
            thickness = tonumber(zones.thickness) or 4.0,
            minZ = tonumber(zones.minZ),
            maxZ = tonumber(zones.maxZ),
        },
        impound = false,
        shared = false,
        persist = source.persist == true,
        spawnPoint = spawnPoints,
        spawnPointVehicle = spawnModels,
        interaction = source.interaction,
    }
end

---@param options table
---@return table result
local function commitPropertyGarageDraft(options)
    if type(options) ~= "table" or options.propertyId == nil or type(options.draft) ~= "table" then
        return propertyGarageResult(false, "invalid_options", "propertyId e draft sao obrigatorios.")
    end

    local propertyId = tostring(options.propertyId)
    local draft = options.draft
    if type(draft.label) ~= "string" or type(draft.garage) ~= "table" then
        return propertyGarageResult(false, "invalid_draft", "Os dados temporarios da garagem sao invalidos.")
    end

    local serializedGarage, serializationError = serializePropertyGarageDraft(draft)
    if not serializedGarage then
        return propertyGarageResult(false, "invalid_draft", serializationError)
    end

    local preflight = GarageBridge.callback.await(
        "forge_garage:cb_server:canCreatePropertyGarage",
        false,
        propertyId
    )
    if not preflight or not preflight.success then
        return preflight or propertyGarageResult(false, "preflight_failed", "Nao foi possivel validar a garagem.")
    end

    return GarageBridge.callback.await(
        "forge_garage:cb_server:createPropertyGarage",
        false,
        {
            propertyId = propertyId,
            label = options.label or ('%s #%s'):format(draft.label, propertyId),
            invokingResource = GetInvokingResource() or GetCurrentResourceName(),
            garage = serializedGarage,
        }
    ) or propertyGarageResult(false, "save_failed", "Nao foi possivel salvar a garagem.")
end

exports("commitPropertyGarageDraft", commitPropertyGarageDraft)
--- Delete garage by index
local function delete(self)
    admin.zones()[self.label --[[@as string]]] = nil
    if not admin.save() then return end
    admin.notify(GarageBridge.locale("notify.admin.success_deleted", self.label --[[@as string]]), "success")
    listGarage()
end

--- Set blip garage
local function setBlip(self)
    local k, v = self.k, self.v ---@type string, GarageData
    local blipContext = {
        id = "blip_setting",
        title = GarageBridge.locale("context.admin.blip_setting"),
        menu = self.parentMenu or "rhd:action_garage",
        onBack = function()

        end,
        options = {
            {
                title = GarageBridge.locale("context.admin.blip_edit"),
                icon = "pen-to-square",
                onSelect = function ()
                    local gBlip = v.blip

                    local placeholder = {
                        type = gBlip and gBlip.type or '',
                        color = gBlip and gBlip.color or '',
                        label = gBlip and gBlip.label or k
                    }

                    local blipinput = admin.inputDialog('BLIP', {
                        { type = 'number', label = GarageBridge.locale("input.admin.creator_bliptype"), required = true, default = placeholder.type },
                        { type = 'number', label = GarageBridge.locale("input.admin.creator_blipcolor"), required = true, default = placeholder.color },
                        { type = 'input', label = GarageBridge.locale("input.admin.creator_bliplabel"), required = true, default = placeholder.label },
                    })

                    if blipinput then
                        admin.zones()[k].blip = {
                            type = blipinput[1],
                            color = blipinput[2],
                            label = blipinput[3]
                        }
                        if not admin.save() then return end
                        admin.notify(GarageBridge.locale("notify.admin.success_editblip"), "success")
                    end
                    setBlip({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
                end
            },
            {
                title = GarageBridge.locale("context.admin.blip_remove"),
                icon = "trash",
                onSelect = function()
                    admin.zones()[k].blip = nil
                    if not admin.save() then return end
                    admin.notify("Blip berhasil di hapus", "success")
                    setBlip({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
                end
            }
        }
    }
    admin.menu(blipContext)
end

--- Change garage locations
local function changeLocation(self)
    local started = admin.tool(function(done)
        return pr_lib.devtools.drawPolyzone3D({
            minPoints = 3,
            wallHeight = 4.0,
            freezePlayer = true,
        }, done)
    end, function(points, bounds)
            local Zones = buildGarageZone(points, bounds)
            if not Zones then
                returnToContext(self.returnMenu)
                return
            end

            admin.zones()[self.label --[[@as string]]].zones = Zones
            if not admin.save() then return end
            admin.notify(GarageBridge.locale("notify.admin.success_changelocation"), "success")
            returnToContext(self.returnMenu)
        end)

    if not started then
        returnToContext(self.returnMenu)
    end
end

--- Teleport to garage location
local function teleportToLocation(self)
    local coords = self.coords --[[@as vector3]]
    if not coords then
        admin.notify("Esta garagem ainda nao possui local configurado.", "error")
        returnToContext(self.returnMenu)
        return
    end

    DoScreenFadeOut(500)
    Wait(1000)
    SetPedCoordsKeepVehicle(GarageBridge.cache.ped, coords.x, coords.y, coords.z)
    DoScreenFadeIn(500)
    returnToContext(self.returnMenu)
end

local function currentCoords()
    local coords = GetEntityCoords(GarageBridge.cache.ped)
    local heading = GetEntityHeading(GarageBridge.cache.ped)
    return vec4(coords.x, coords.y, coords.z, heading)
end

local function iplAccessOptions()
    return {
        { value = "both", label = "A pe e veiculo" },
        { value = "ped", label = "Somente a pe" },
        { value = "vehicle", label = "Somente veiculo" }
    }
end

local function accessModeLabel(mode)
    if mode == "ped" then return "Somente a pe" end
    if mode == "vehicle" then return "Somente veiculo" end
    return "A pe e veiculo"
end

local function normalizeAccessMode(mode)
    if mode == "ped" or mode == "vehicle" or mode == "both" then
        return mode
    end

    return "both"
end

local function modeAllowsVehicle(mode)
    return mode == "vehicle" or mode == "both" or mode == nil
end

local function modeAllowsPed(mode)
    return mode == "ped" or mode == "both" or mode == nil
end

local function pointFromVehiclePlacement(placement)
    if type(placement) ~= "table" then return nil end
    local coords = type(placement.coords) == "table" and placement.coords or placement
    return vec4(
        tonumber(coords.x or coords[1]) or 0.0,
        tonumber(coords.y or coords[2]) or 0.0,
        tonumber(coords.z or coords[3]) or 0.0,
        tonumber(placement.heading or coords.w or coords.h or coords[4]) or 0.0
    )
end

local function placeIplVehiclePoint(label, defaultHeading, cb)
    if not pr_lib or not pr_lib.devtools or type(pr_lib.devtools.placeVehicle) ~= "function" then
        admin.notify("DevTools do pr_bridge indisponivel para posicionar veiculo.", "error", 8000)
        return false
    end

    admin.notify(label .. ": posicione o veiculo e pressione ENTER para salvar.", "inform", 8000)
    local started = admin.tool(function(done)
        return pr_lib.devtools.placeVehicle("kuruma", 1, done, {
            preview = true,
            freezePlayer = true,
            heading = defaultHeading,
            heightOffset = 0.0,
            heightStep = 0.01,
            modelTimeout = 5000,
        })
    end, function(placement)
        local point = pointFromVehiclePlacement(placement)
        if not point then admin.notify("Posicionamento cancelado.", "inform") end
        cb(point)
    end)

    if started ~= true then
        admin.notify("Nao foi possivel iniciar o posicionador de veiculo.", "error")
        return false
    end

    return true
end

local function ensureIplData(k)
    admin.zones()[k].ipl = admin.zones()[k].ipl or {}
    admin.zones()[k].ipl.enabled = true
    admin.zones()[k].ipl.bucket = admin.zones()[k].ipl.bucket or getIplBucket(k)
    admin.zones()[k].ipl.allowVehicle = admin.zones()[k].ipl.allowVehicle ~= false
    admin.zones()[k].ipl.entries = admin.zones()[k].ipl.entries or {}
    if admin.zones()[k].ipl.entry and #admin.zones()[k].ipl.entries == 0 then
        admin.zones()[k].ipl.entries[1] = {
            label = "Entrada 1",
            coords = admin.zones()[k].ipl.entry,
            mode = admin.zones()[k].ipl.allowVehicle == false and "ped" or "both"
        }
    end
    admin.zones()[k].ipl.floors = admin.zones()[k].ipl.floors or {}
    admin.zones()[k].ipl.parkingSpots = admin.zones()[k].ipl.parkingSpots or {}
    if admin.zones()[k].ipl.exit and #admin.zones()[k].ipl.floors == 0 then
        admin.zones()[k].ipl.floors[1] = {
            label = "Andar 1",
            coords = admin.zones()[k].ipl.exit,
            mode = admin.zones()[k].ipl.allowVehicle == false and "ped" or "both"
        }
    end
    admin.zones()[k].ipl.entry = admin.zones()[k].ipl.entries[1] and admin.zones()[k].ipl.entries[1].coords or admin.zones()[k].ipl.entry
    admin.zones()[k].ipl.exit = admin.zones()[k].ipl.floors[1] and admin.zones()[k].ipl.floors[1].coords or admin.zones()[k].ipl.exit
    admin.zones()[k].persist = true
    admin.zones()[k].interaction = nil
    return admin.zones()[k].ipl
end

local function hasValidIplEntry(data)
    if data and type(data.entries) == "table" then
        for i = 1, #data.entries do
            if data.entries[i] and (data.entries[i].coords or data.entries[i].x) then
                return true
            end
        end
    end

    return data and data.entry ~= nil
end

local teleportToIplPoint

local function applyIplModel(self)
    local selected = getGarageIplByIndex(self.index)
    if not selected then
        returnToContext(self.returnMenu)
        return
    end

    local data = ensureIplData(self.k)
    if not hasValidIplEntry(data) then
        admin.notify("Crie uma entrada externa antes de selecionar o modelo IPL.", "error", 8000)
        returnToContext(self.returnMenu)
        return
    end

    if formatIplName(data.model) ~= formatIplName(selected.ipl) then
        GarageVisualClient.cancel()
        GarageVisualClient.reset(self.k)
        if data.manager then admin.notify('Modelo alterado: reposicione o painel de layout no novo interior.', 'inform') end
        data.manager, data.visual = nil, nil
        data.visualRevision = (data.visualRevision or 0) + 1
    end
    data.label = selected.label
    data.model = selected.ipl
    data.preview = selected.preview
    data.floors = selected.floors or data.floors or {}
    if selected.preview and #data.floors == 0 then
        data.floors[1] = {
            label = "Andar 1",
            coords = selected.preview
        }
        data.exit = selected.preview
    end
    if not admin.save() then return end

    gzf.setVisualGarage(self.k)
    if selected.preview then
        teleportToIplPoint({ garage = self.k, coords = selected.preview, bucket = data.bucket, ipl = data.model })
    elseif not prepareGarageIpl(data.model) then
        returnToContext(self.returnMenu)
        return
    end

    admin.notify("Modelo IPL selecionado: " .. selected.label, "success", 8000)
    returnToContext(self.returnMenu)
end

local function setIplModel(self)
    local data = ensureIplData(self.k)
    if not hasValidIplEntry(data) then
        admin.notify("Crie uma entrada externa antes de selecionar o modelo IPL.", "error", 8000)
        returnToContext(self.returnMenu)
        return
    end

    local current = data.model
    local contextId = "rhd:ipl_models_" .. self.k
    local options = {}

    for i = 1, #(Config.GarageIpls or {}) do
        local item = Config.GarageIpls[i]
        local selected = current and formatIplName(current) == formatIplName(item.ipl)
        options[#options + 1] = {
            title = item.label,
            icon = selected and "circle-check" or "warehouse",
            description = ("IPL tecnico: %s%s"):format(formatIplName(item.ipl), item.preview and " | Preview disponivel" or " | Sem preview configurado"),
            onSelect = applyIplModel,
            args = {
                k = self.k,
                index = i,
                returnMenu = self.returnMenu
            }
        }
    end

    if #options == 0 then
        admin.notify("Nenhum modelo IPL foi configurado em Config.GarageIpls.", "error", 8000)
        returnToContext(self.returnMenu)
        return
    end

    admin.menu({
        id = contextId,
        title = "Selecionar Modelo IPL",
        menu = self.returnMenu,
        options = options
    })
end

local function setIplEntry(self)
    local data = ensureIplData(self.k)
    local options = {}

    for i = 1, #data.entries do
        options[#options + 1] = {
            value = i,
            label = data.entries[i].label or ("Entrada " .. i)
        }
    end

    options[#options + 1] = {
        value = 0,
        label = "Adicionar nova entrada"
    }

    local input = admin.inputDialog("Entrada do IPL", {
        { type = "select", label = "Entrada", options = options, default = 0, required = true },
        { type = "input", label = "Nome da entrada", placeholder = "Ex: Rua / Fundos / Subsolo", required = false },
        { type = "select", label = "Permitir acesso", options = iplAccessOptions(), default = data.entries[1] and data.entries[1].mode or "both", required = true }
    })

    if not input then
        returnToContext(self.returnMenu)
        return
    end

    local index = tonumber(input[1]) or 0
    local mode = input[3] or "both"
    local label = input[2]
    if utils.string.isEmpty(label or "") then
        label = index > 0 and data.entries[index] and data.entries[index].label or ("Entrada " .. (#data.entries + 1))
    end

    local function saveEntry(coords)
        if not coords then
            returnToContext(self.returnMenu)
            return
        end

        local entry = {
            label = label,
            coords = coords,
            mode = mode
        }

        if index > 0 and data.entries[index] then
            data.entries[index] = entry
        else
            data.entries[#data.entries + 1] = entry
        end

        data.entry = data.entries[1] and data.entries[1].coords or data.entry
        if not admin.save() then return end
        admin.notify("Entrada do IPL salva com sucesso.", "success")
        returnToContext(self.returnMenu)
    end

    if modeAllowsVehicle(mode) then
        if not placeIplVehiclePoint("Entrada do IPL", data.entries[index] and data.entries[index].coords and data.entries[index].coords.w, saveEntry) then
            returnToContext(self.returnMenu)
        end
    else
        saveEntry(currentCoords())
    end
end

local function setIplFloor(self)
    local data = ensureIplData(self.k)
    local options = {}

    for i = 1, #data.floors do
        options[#options + 1] = {
            value = i,
            label = ("%s | %s"):format(data.floors[i].label or ("Andar " .. i), accessModeLabel(data.floors[i].mode))
        }
    end

    options[#options + 1] = {
        value = 0,
        label = "Adicionar novo andar"
    }

    local selection = admin.inputDialog("Elevador do IPL", {
        { type = "select", label = "Ponto do elevador", options = options, default = 0, required = true }
    })

    if not selection then
        returnToContext(self.returnMenu)
        return
    end

    local index = tonumber(selection[1]) or 0
    local current = index > 0 and data.floors[index] or nil
    local input = admin.inputDialog(index > 0 and "Editar elevador" or "Novo elevador", {
        {
            type = "input",
            label = "Nome do andar",
            placeholder = "Ex: Andar 1 / Subsolo / Oficina",
            default = current and current.label or nil,
            required = false
        },
        {
            type = "select",
            label = "Tipo de elevador",
            options = iplAccessOptions(),
            default = current and current.mode or "both",
            required = true
        }
    })

    if not input then
        returnToContext(self.returnMenu)
        return
    end

    local label = input[1]
    local mode = input[2] or "both"
    if utils.string.isEmpty(label or "") then
        label = index > 0 and data.floors[index] and data.floors[index].label or ("Andar " .. (#data.floors + 1))
    end

    local function saveFloor(coords)
        if not coords then
            returnToContext(self.returnMenu)
            return
        end

        local floor = {
            label = label,
            coords = coords,
            mode = mode
        }

        if index > 0 and data.floors[index] then
            data.floors[index] = floor
        else
            data.floors[#data.floors + 1] = floor
        end

        data.exit = data.floors[1] and data.floors[1].coords or data.exit
        if not admin.save() then return end
        admin.notify("Ponto de elevador salvo com sucesso.", "success")
        returnToContext(self.returnMenu)
    end

    if modeAllowsVehicle(mode) then
        if not placeIplVehiclePoint("Elevador interno do IPL", data.floors[index] and data.floors[index].coords and data.floors[index].coords.w, saveFloor) then
            returnToContext(self.returnMenu)
        end
    else
        saveFloor(currentCoords())
    end
end

local function setIplParkingSpot(self)
    local data = ensureIplData(self.k)
    local existing = { c = {}, v = {} }

    for i = 1, #data.parkingSpots do
        local spot = data.parkingSpots[i]
        existing.c[i] = spot.coords
        existing.v[i] = spot.vehicle or spot.model or "kuruma"
    end

    local result = admin.world(spawnPoint.create, nil, false, existing, admin.zones()[self.k].type, true)
    if not result then
        returnToContext(self.returnMenu)
        return
    end

    data.parkingSpots = {}
    for i = 1, #(result.c or {}) do
        data.parkingSpots[i] = {
            label = "Vaga " .. i,
            coords = result.c[i],
            vehicle = result.v and result.v[i] or nil,
            radius = 3.0
        }
    end

    GarageParkingEditor.afterSpots(self.k, admin)
    if not admin.save() then return end
    admin.notify("Vagas IPL atualizadas com sucesso.", "success")
    returnToContext(self.returnMenu)
end

local function listIplParkingSpots(self)
    local data = ensureIplData(self.k)
    local contextId = "rhd:ipl_parking_" .. self.k
    local context = {
        id = contextId,
        title = "Vagas IPL: " .. self.k,
        menu = self.parentMenu or "rhd:action_garage",
        options = {
            {
                title = "Editar Vagas",
                icon = "square-parking",
                description = "Usa o criador original de vagas, sem limitar por polyzone.",
                onSelect = setIplParkingSpot,
                args = { k = self.k, returnMenu = contextId }
            }
        }
    }

    for i = 1, #data.parkingSpots do
        local spot = data.parkingSpots[i]
        context.options[#context.options + 1] = {
            title = spot.label or ("Vaga " .. i),
            icon = "location-dot",
            description = ("Raio: %sm"):format(spot.radius or 3.0),
            onSelect = teleportToIplPoint,
            args = { garage = self.k, coords = spot.coords, bucket = data.bucket, ipl = data.model, returnMenu = contextId }
        }
    end

    admin.menu(context)
end

local listIplFloors

local function deleteIplFloor(self)
    local data = ensureIplData(self.k)
    local floor = data.floors[self.index]
    if not floor then
        listIplFloors({ k = self.k, mode = self.mode, parentMenu = self.parentMenu })
        return
    end

    if #data.floors <= 1 and data.model then
        admin.notify("Nao e possivel apagar o ultimo elevador interno enquanto houver um modelo IPL selecionado.", "error", 8000)
        returnToContext(self.returnMenu)
        return
    end

    local confirmed = admin.alertDialog({
        header = "Apagar Andar",
        content = ("Deseja apagar o andar/elevador interno **%s**?"):format(floor.label or self.index),
        centered = true,
        cancel = true
    }) == "confirm"

    if not confirmed then
        returnToContext(self.returnMenu)
        return
    end

    table.remove(data.floors, self.index)
    data.exit = data.floors[1] and data.floors[1].coords or nil
    if not admin.save() then return end
    admin.notify("Andar/elevador interno apagado com sucesso.", "success")
    listIplFloors({ k = self.k, mode = self.mode, parentMenu = self.parentMenu })
end

local function openIplFloorActions(self)
    local data = ensureIplData(self.k)
    local floor = data.floors[self.index]
    if not floor then
        listIplFloors({ k = self.k, mode = self.mode, parentMenu = self.parentMenu })
        return
    end

    local contextId = ("rhd:ipl_floor_actions_%s_%s"):format(self.k, self.index)
    admin.menu({
        id = contextId,
        title = floor.label or ("Andar " .. self.index),
        menu = self.listMenu,
        options = {
            {
                title = "Teleportar para o Andar",
                icon = "location-dot",
                description = "Carrega o IPL e teleporta para este elevador interno.",
                onSelect = teleportToIplPoint,
                args = { garage = self.k, coords = floor.coords, bucket = data.bucket, ipl = data.model, returnMenu = contextId }
            },
            {
                title = "Apagar Andar",
                icon = "trash",
                description = "Remove permanentemente este elevador interno.",
                onSelect = deleteIplFloor,
                args = {
                    k = self.k,
                    index = self.index,
                    mode = self.mode,
                    parentMenu = self.parentMenu,
                    returnMenu = contextId
                }
            }
        }
    })
end

listIplFloors = function(self)
    local data = ensureIplData(self.k)
    local mode = self.mode
    local modeTitles = {
        ped = "Elevadores a pe",
        vehicle = "Elevadores de veiculo",
        both = "Elevadores mistos"
    }
    local contextId = ("rhd:ipl_floors_%s_%s"):format(self.k, mode or "all")
    local context = {
        id = contextId,
        title = (modeTitles[mode] or "Todos os elevadores") .. ": " .. self.k,
        menu = self.parentMenu or ("rhd:ipl_elevators_" .. self.k),
        options = {}
    }

    for i = 1, #data.floors do
        local floor = data.floors[i]
        local floorMode = normalizeAccessMode(floor.mode)
        if not mode or floorMode == mode then
            context.options[#context.options + 1] = {
                title = floor.label or ("Andar " .. i),
                icon = floorMode == "ped" and "person" or floorMode == "vehicle" and "car" or "people-arrows-left-right",
                description = "Dentro do IPL | Tipo de acesso: " .. accessModeLabel(floorMode),
                onSelect = openIplFloorActions,
                args = {
                    k = self.k,
                    index = i,
                    mode = mode,
                    parentMenu = self.parentMenu,
                    listMenu = contextId
                }
            }
        end
    end

    if #context.options == 0 then
        context.options[#context.options + 1] = {
            title = "Nenhum andar configurado",
            icon = "circle-info",
            disabled = true
        }
    end

    admin.menu(context)
end

local function listIplElevators(self)
    local data = ensureIplData(self.k)
    local contextId = "rhd:ipl_elevators_" .. self.k
    local counts = { ped = 0, vehicle = 0, both = 0 }

    for i = 1, #data.floors do
        local mode = normalizeAccessMode(data.floors[i].mode)
        counts[mode] = (counts[mode] or 0) + 1
    end

    admin.menu({
        id = contextId,
        title = "Elevadores Internos: " .. self.k,
        menu = self.parentMenu or ("rhd:ipl_elevator_system_" .. self.k),
        options = {
            {
                title = "Adicionar/Atualizar Elevador Interno",
                icon = "plus",
                description = "Salva o ponto interno, nome do andar e tipo de acesso.",
                onSelect = setIplFloor,
                args = { k = self.k, returnMenu = contextId }
            },
            {
                title = "Elevadores a Pe",
                icon = "person",
                description = ("Andares exclusivos para pedestres: %s"):format(counts.ped),
                onSelect = listIplFloors,
                args = { k = self.k, mode = "ped", parentMenu = contextId }
            },
            {
                title = "Elevadores de Veiculo",
                icon = "car",
                description = ("Andares exclusivos para veiculos: %s"):format(counts.vehicle),
                onSelect = listIplFloors,
                args = { k = self.k, mode = "vehicle", parentMenu = contextId }
            },
            {
                title = "Elevadores Mistos",
                icon = "people-arrows-left-right",
                description = ("Disponiveis nos dois tipos de elevador: %s"):format(counts.both),
                onSelect = listIplFloors,
                args = { k = self.k, mode = "both", parentMenu = contextId }
            }
        }
    })
end

local function listIplEntries(self)
    local data = ensureIplData(self.k)
    local contextId = "rhd:ipl_entries_" .. self.k
    local hasPedElevator = false
    local hasVehicleElevator = false

    for i = 1, #data.floors do
        local floorMode = normalizeAccessMode(data.floors[i].mode)
        hasPedElevator = hasPedElevator or modeAllowsPed(floorMode)
        hasVehicleElevator = hasVehicleElevator or modeAllowsVehicle(floorMode)
    end

    local context = {
        id = contextId,
        title = "Elevadores Externos: " .. self.k,
        menu = self.parentMenu or ("rhd:ipl_elevator_system_" .. self.k),
        options = {
            {
                title = "Adicionar/Atualizar Elevador Externo",
                icon = "door-open",
                description = "Ponto fora do IPL usado para entrar ou sair da garagem.",
                onSelect = setIplEntry,
                args = { k = self.k, returnMenu = contextId }
            }
        }
    }

    for i = 1, #data.entries do
        local entry = data.entries[i]
        local entryMode = normalizeAccessMode(entry.mode)
        local warnings = {}

        if modeAllowsPed(entryMode) and not hasPedElevator then
            warnings[#warnings + 1] = "sem elevador a pe"
        end
        if modeAllowsVehicle(entryMode) and not hasVehicleElevator then
            warnings[#warnings + 1] = "sem elevador de veiculo"
        end

        local description = "Fora do IPL | Acesso: " .. accessModeLabel(entryMode)
        if #warnings > 0 then
            description = description .. " | ATENCAO: " .. table.concat(warnings, ", ")
        end

        context.options[#context.options + 1] = {
            title = entry.label or ("Entrada " .. i),
            icon = #warnings > 0 and "triangle-exclamation" or "location-dot",
            description = description,
            onSelect = teleportToIplPoint,
            args = { coords = entry.coords, bucket = 0, unloadIpl = true, returnMenu = contextId }
        }
    end

    admin.menu(context)
end

local function listIplElevatorSystem(self)
    local data = ensureIplData(self.k)
    local contextId = "rhd:ipl_elevator_system_" .. self.k

    admin.menu({
        id = contextId,
        title = "Sistema de Elevadores: " .. self.k,
        menu = "rhd:ipl_settings_" .. self.k,
        options = {
            {
                title = "Elevadores Externos",
                icon = "door-open",
                description = ("Fora do IPL | Entrada e saida | Total: %s"):format(#(data.entries or {})),
                onSelect = listIplEntries,
                args = { k = self.k, parentMenu = contextId }
            },
            {
                title = "Elevadores Internos",
                icon = "layer-group",
                description = ("Dentro do IPL | Comunicacao entre andares | Total: %s"):format(#(data.floors or {})),
                onSelect = listIplElevators,
                args = { k = self.k, parentMenu = contextId }
            }
        }
    })
end

local function listIplTeleports(self)
    local data = ensureIplData(self.k)
    local contextId = "rhd:ipl_teleports_" .. self.k
    local options = {}

    for i = 1, #data.entries do
        local entry = data.entries[i]
        options[#options + 1] = {
            title = "Entrada: " .. (entry.label or i),
            icon = "door-open",
            description = "Exterior | " .. accessModeLabel(entry.mode),
            onSelect = teleportToIplPoint,
            args = { coords = entry.coords, bucket = 0, unloadIpl = true, returnMenu = contextId }
        }
    end

    for i = 1, #data.floors do
        local floor = data.floors[i]
        options[#options + 1] = {
            title = "Elevador: " .. (floor.label or i),
            icon = "layer-group",
            description = "Interior | " .. accessModeLabel(floor.mode),
            onSelect = teleportToIplPoint,
            args = { garage = self.k, coords = floor.coords, bucket = data.bucket, ipl = data.model, returnMenu = contextId }
        }
    end

    if #options == 0 then
        options[1] = {
            title = "Nenhum ponto configurado",
            icon = "circle-info",
            disabled = true
        }
    end

    admin.menu({
        id = contextId,
        title = "Teleportes: " .. self.k,
        menu = "rhd:ipl_settings_" .. self.k,
        options = options
    })
end

function teleportToIplPoint(self)
    local coords = self.coords
    if not coords then
        admin.notify("Este ponto ainda nao foi configurado.", "error")
        returnToContext(self.returnMenu)
        return
    end

    DoScreenFadeOut(500)
    while not IsScreenFadedOut() do
        Wait(0)
    end

    SetFocusPosAndVel(coords.x, coords.y, coords.z, 0.0, 0.0, 0.0)
    NewLoadSceneStartSphere(coords.x, coords.y, coords.z, 50.0, 0)

    if self.ipl then
        gzf.setVisualGarage(self.garage)
        prepareGarageIpl(self.ipl, coords)
    elseif self.unloadIpl then
        unloadGarageIpl()
    end

    TriggerServerEvent("forge_garage:server:setPlayerGarageBucket", self.bucket or 0)
    Wait(150)
    SetPedCoordsKeepVehicle(GarageBridge.cache.ped, coords.x, coords.y, coords.z)
    SetEntityHeading(GarageBridge.cache.ped, coords.w or 0.0)

    local vehicle = GarageBridge.cache.vehicle or GetVehiclePedIsIn(GarageBridge.cache.ped, false)
    if vehicle and vehicle ~= 0 and DoesEntityExist(vehicle) then
        SetEntityHeading(vehicle, coords.w or 0.0)
    end

    local deadline = GetGameTimer() + 5000
    RequestCollisionAtCoord(coords.x, coords.y, coords.z)
    while not HasCollisionLoadedAroundEntity(GarageBridge.cache.ped) and GetGameTimer() < deadline do
        RequestCollisionAtCoord(coords.x, coords.y, coords.z)
        Wait(0)
    end


    NewLoadSceneStop()
    ClearFocus()

    DoScreenFadeIn(500)
    returnToContext(self.returnMenu)
end

local function toggleIplVehicleAccess(self)
    local data = ensureIplData(self.k)
    data.allowVehicle = not data.allowVehicle
    if not admin.save() then return end
    admin.notify("Entrada com veiculo alterada.", "success")
end

local function visualManagerOptions(self)
    local k = self.k
    local data = ensureIplData(k)
    local manager = GarageVisual.manager(data.manager)
    local catalog = GarageVisual.catalog(data)
    local floor = data.floors and data.floors[1]
    local interiorPoint = floor and (floor.coords or floor) or data.preview
    local id = 'rhd:ipl_visual_config_' .. k
    local function reopen() visualManagerOptions({ k = k }) end
    local function save(value)
        local result = admin.await('forge_garage:visual:configure', false, k, value)
        if result and result.success then
            if admin.hosted() then
                admin.zones()[k].ipl.manager = result.manager or nil
            else
                admin.zones()[k].ipl.manager = value or nil
                gzf.refresh()
                gzf.setVisualGarage(k)
            end
        end
        admin.notify(result and result.message or 'Não foi possível salvar.', result and result.success and 'success' or 'error')
        reopen()
    end
    local function configure(position)
        local input = admin.inputDialog('Acesso ao gerenciador', {
            { type = 'select', label = 'Quem pode alterar o visual?', required = true,
                default = manager and manager.access or 'public', options = {
                    { value = 'public', label = 'Público — usuários da garagem' },
                    { value = 'residential', label = 'Residencial — moradores autorizados' },
                } },
        })
        if not input then return reopen() end
        local propertyId
        if input[1] == 'residential' then
            local rows = admin.await('forge_garage:visual:properties', false) or {}
            local properties = {}
            for _, row in ipairs(rows) do
                properties[#properties+1] = { value = tostring(row.property_id), label = ('Imóvel %s — %s'):format(row.property_id, row.street or '') }
            end
            if #properties == 0 then
                admin.notify('Nenhum imóvel disponível no forge-housing.', 'error')
                return reopen()
            end
            local selected = admin.inputDialog('Vincular residência', {
                { type = 'select', label = 'Imóvel', options = properties, searchable = true, required = true, default = manager and manager.propertyId }
            })
            if not selected then return reopen() end
            propertyId = selected[1]
        end
        if not position and manager then
            manager.access, manager.propertyId = input[1], propertyId
            return save(manager)
        end
        local models, seen = {}, {}
        local function addModel(model)
            if type(model) ~= 'string' or seen[model] then return end
            local hash = joaat(model)
            if IsModelInCdimage(hash) and IsModelAPed(hash) then
                seen[model] = true
                models[#models+1] = { value = model, label = model }
            end
        end
        addModel(manager and manager.model or 'a_m_m_business_01')
        for _, model in ipairs(GarageBridge.loadJson('data.peds') or {}) do addModel(model) end
        local selected = admin.inputDialog('NPC do painel de layout', {
            { type = 'select', label = 'Modelo do NPC', options = models, searchable = true, required = true,
                default = manager and manager.model or 'a_m_m_business_01' },
            { type = 'number', label = 'Distância de interação', default = manager and manager.radius or 2.0, min = 1, max = 3, precision = 1, required = true },
        })
        if not selected then return reopen() end
        GarageVisualClient.editNpc(true)
        admin.notify('Posicione e gire o NPC no interior. Clique para fixar e ENTER para salvar.', 'inform')
        local finished = false
        local function finish(placement)
            if finished then return end
            finished = true
            local value = placement and GarageVisual.pedPlacement(placement, input[1], propertyId, selected[2])
            if value then
                save(value)
            else
                if placement then admin.notify('Posicionamento do NPC inválido.', 'error') end
                reopen()
            end
            GarageVisualClient.editNpc(false)
        end
        local started = admin.tool(function(done)
            return pr_lib.devtools.placePed(selected[1], 1, done, {
                preview = true, freezePlayer = true, heading = manager and manager.heading or 0.0,
                heightOffset = 0.0, heightStep = 0.01, modelTimeout = 5000,
            })
        end, finish)
        if not started then finish(nil) end
    end
    local options = {
        { title = 'Ir ao interior para posicionar', icon = 'warehouse', disabled = not interiorPoint,
            description = 'Teleporta ao primeiro elevador interno ou ao preview do modelo.',
            onSelect = function()
                teleportToIplPoint({ garage = k, coords = interiorPoint, ipl = data.model, bucket = data.bucket, returnMenu = id })
                gzf.setVisualGarage(k)
            end },
        { title = manager and 'Mover / trocar NPC do painel' or 'Criar NPC do painel', icon = 'location-dot', disabled = not catalog,
            description = catalog and 'Modelo, posição e rotação com preview no DevTools do PR Bridge.' or 'Este modelo ainda não possui variações cadastradas.',
            onSelect = function() configure(true) end },
        { title = 'Editar acesso do painel', icon = 'key', disabled = not manager,
            description = manager and (manager.access == 'residential' and ('Residencial — imóvel ' .. manager.propertyId) or 'Público — usuários da garagem'),
            onSelect = function() configure(false) end },
        { title = 'Teleportar ao ponto do painel', icon = 'person-walking', disabled = not manager,
            onSelect = function()
                -- Stand beside the NPC rather than teleporting inside its collision.
                local heading = math.rad(manager.heading)
                local coords = { x = manager.coords.x + math.cos(heading) * 1.2,
                    y = manager.coords.y + math.sin(heading) * 1.2, z = manager.coords.z, w = manager.heading }
                teleportToIplPoint({ garage = k, coords = coords, ipl = data.model, bucket = data.bucket, returnMenu = id })
                gzf.setVisualGarage(k)
            end },
        { title = 'Remover ponto do painel', icon = 'trash', disabled = not manager,
            onSelect = function()
                local answer = admin.alertDialog({ header = 'Remover gerenciador?', content = 'O visual salvo será mantido.', cancel = true })
                if answer == 'confirm' then save(false) else reopen() end
            end },
    }
    if not admin.hosted() then
        table.insert(options, #options, {
            title = 'Abrir e pré-visualizar aparência', icon = 'palette', disabled = not manager or not catalog,
            description = 'Use estando próximo do ponto configurado.',
            onSelect = function() GarageVisualClient.open(k, id) end,
        })
    end
    admin.menu({ id = id, title = 'Painel de layout — ' .. k, menu = 'rhd:ipl_settings_' .. k, options = options })
end

local function iplOptions(self)
    local k, v = self.k, self.v
    local data = ensureIplData(k)
    local hasEntry = hasValidIplEntry(data)
    local contextId = "rhd:ipl_settings_" .. k

    local context = {
        id = contextId,
        title = "IPL: " .. k,
        menu = "rhd:action_garage",
        options = {
            {
                title = "Modelo IPL",
                icon = "warehouse",
                description = not hasEntry and "Bloqueado: crie primeiro uma entrada externa de seguranca."
                    or data.model and ("Atual: " .. (data.label or formatIplName(data.model)))
                    or "Nenhum modelo definido. Selecione para carregar o preview.",
                disabled = not hasEntry,
                onSelect = setIplModel,
                args = { k = k, v = v, returnMenu = contextId }
            },
            {
                title = "Sistema de Elevadores",
                icon = "layer-group",
                description = ("Externos: %s | Internos: %s"):format(#(data.entries or {}), #(data.floors or {})),
                onSelect = listIplElevatorSystem,
                args = { k = k }
            },
            {
                title = "Vagas IPL",
                icon = "square-parking",
                description = ("Criar e visualizar vagas | Total: %s"):format(#(data.parkingSpots or {})),
                onSelect = listIplParkingSpots,
                args = { k = k, parentMenu = contextId }
            },
            {
                title = "Painel de layout",
                icon = "palette",
                description = data.manager and "Ponto configurado: acesso, acabamento e cores do IPL." or "Configurar ponto de acesso público ou residencial.",
                onSelect = visualManagerOptions,
                args = { k = k }
            },
            {
                title = "Teleportes de Configuracao",
                icon = "location-dot",
                description = "Entradas externas e todos os elevadores internos.",
                onSelect = listIplTeleports,
                args = { k = k }
            }
        }
    }

    admin.menu(context)
end

--- Change garage label
local function changeGarageLabel(self)
    local k, v = self.k, self.v ---@type string, GarageData
    
    local inputLabel = admin.inputDialog(GarageBridge.locale("input.admin.header_changelabel"), {
        { type = 'input', label = GarageBridge.locale("input.admin.label_changelabel"), placeholder = 'Alta Garage, Pilbox Garage, Etc', required = true, min = 1 },
    })

    if inputLabel then
        local newLabel = inputLabel[1]
        admin.zones()[newLabel] = v
        admin.zones()[k] = nil
        if not admin.save() then return end
        admin.notify(GarageBridge.locale("notify.admin.success_changelabel", newLabel))
        listGarage()
    else
        returnToContext(self.returnMenu)
    end
end

--- Edit the spawn point
local function setspawnpoint(self)
    local k, v = self.k, self.v ---@type string, GarageData
    if not v.zones then
        admin.notify("Garagens IPL nao usam locais de spawn por polyzone.", "error")
        returnToContext(self.returnMenu)
        return
    end

    local asp = v.spawnPoint or {}
    local avsp = v.spawnPointVehicle or {}
    local noEmpty = asp and #asp > 0

    local context = {
        id = 'rhd:csp',
        title = 'Spawn Point',
        options = {},
        onBack = function ()
            
        end,
        menu = 'rhd:action_garage'
    }

    if noEmpty then
        for i = 1, #asp do
            context.options[#context.options + 1] = {
                title = "Point #" .. i,
                icon = "location-dot",
                description = "click me to teleport to my location",
                onSelect = function()
                    local coords = asp[i]
                    DoScreenFadeOut(500)
                    Wait(1000)
                    SetPedCoordsKeepVehicle(GarageBridge.cache.ped, coords.x, coords.y, coords.z)
                    DoScreenFadeIn(500)
                    setspawnpoint({ k = k, v = admin.zones()[k], returnMenu = self.returnMenu })
                end
            }
        end
    end

    context.options[#context.options+1] = {
        title = "Edit Point",
        icon = "pen-to-square",
        onSelect = function ()
            local sp = { c = asp, v = avsp }
            local pr = admin.world(spawnPoint.create, v.zones, true, sp, v.type) ---@type table<string, vector3[]|string[]>
            if not pr then
                setspawnpoint({ k = k, v = admin.zones()[k], returnMenu = self.returnMenu })
                return
            end
            admin.zones()[k].spawnPoint = pr.c
            admin.zones()[k].spawnPointVehicle = pr.v
            GarageParkingEditor.afterSpots(k, admin)
            admin.notify("The spawn point has been successfully set", "success", 8000)
            if not admin.save() then return end
            setspawnpoint({ k = k, v = admin.zones()[k], returnMenu = self.returnMenu })
        end
    }
    admin.menu(context)
end

--- Add & Remove job
local function jobOptions(self)
    local k, v = self.k, self.v ---@type string, GarageData

    local contextJob = {
        id = "forge_contextJob",
        title = k,
        menu = self.parentMenu or "rhd:action_garage",
        onBack = function() end,
        options = {}
    }

    if v.job and type(v.job) == "table" then
        for name, grade in pairs(v.job) do
            contextJob.options[#contextJob.options+1] = {
                title = GarageBridge.locale("context.admin.job_description", name, grade),
                icon = "briefcase",
                onSelect = function()
                    local contextJob2 = {
                        id = "forge_contextJob2",
                        title = name,
                        menu = "forge_contextJob",
                        options = {
                            {
                                title = GarageBridge.locale("context.admin.delete"),
                                icon = "trash",
                                onSelect = function ()
                                    v.job[name] = nil

                                    if not next(v.job) then
                                        v.job = nil
                                    end

                                    admin.zones()[k].job = v.job
                                    admin.notify(GarageBridge.locale("notify.admin.success_deleted_access"), "success")
                                    if not admin.save() then return end
                                    jobOptions({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
                                end
                            }
                        }
                    }
                    admin.menu(contextJob2)
                end
            }
        end
    end

    contextJob.options[#contextJob.options+1] = {
        title = GarageBridge.locale("context.admin.add_job"),
        icon = "plus",
        onSelect = function ()
            local input = admin.inputDialog(GarageBridge.locale("input.admin.garage_access"), {
                { type = 'input', label = GarageBridge.locale("input.admin.garage_access_job"), placeholder = 'police, ambulance, etc', required = true },
                { type = 'number', label = GarageBridge.locale("input.admin.garage_access_grade_job"), required = true}
            })

            if input then
                local name, rank = input[1], input[2]
                if not v.job then v.job = {} end
                v.job[name] = rank
                admin.zones()[k].job = v.job
                admin.notify(GarageBridge.locale("notify.admin.success_added_access", input[1]))
                if not admin.save() then return end
            end
            jobOptions({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
        end
    }

    admin.menu(contextJob)
end

--- Add & Remove gang
local function gangOptions(self)
    local k, v = self.k, self.v ---@type string, GarageData

    local contextGang = {
        id = "forge_contextGang",
        title = k,
        menu = self.parentMenu or "rhd:action_garage",
        onBack = function() end,
        options = {}
    }

    if v.gang and type(v.gang) == "table" then
        for name, grade in pairs(v.gang) do
            contextGang.options[#contextGang.options+1] = {
                title = GarageBridge.locale("context.admin.gang_description", name, grade),
                icon = "users",
                onSelect = function()
                    local contextGang2 = {
                        id = "forge_contextGang2",
                        title = name,
                        menu = "forge_contextGang",
                        options = {
                            {
                                title = GarageBridge.locale("context.admin.delete"),
                                icon = "trash",
                                onSelect = function ()
                                    v.gang[name] = nil

                                    if not next(v.gang) then
                                        v.gang = nil
                                    end
                                    
                                    admin.zones()[k].gang = v.gang
                                    admin.notify(GarageBridge.locale("notify.admin.success_deleted_access"), "success")
                                    if not admin.save() then return end
                                    gangOptions({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
                                end
                            }
                        }
                    }
                    admin.menu(contextGang2)
                end
            }
        end
    end

    contextGang.options[#contextGang.options+1] = {
        title = GarageBridge.locale("context.admin.add_gang"),
        icon = "plus",
        onSelect = function ()
            local input = admin.inputDialog(GarageBridge.locale("input.admin.garage_access"), {
                { type = 'input', label = GarageBridge.locale("input.admin.garage_access_gang"), placeholder = 'ballas, vagos, etc', required = true },
                { type = 'number', label = GarageBridge.locale("input.admin.garage_access_grade_gang"), required = true}
            })

            if input then
                if not v.gang then v.gang = {} end
                v.gang[input[1]] = tonumber(input[2])
                admin.zones()[k].gang = v.gang
                admin.notify(GarageBridge.locale("notify.admin.success_added_access", input[1]))
                if not admin.save() then return end
            end
            gangOptions({ k = k, v = admin.zones()[k], parentMenu = self.parentMenu })
        end
    }

    admin.menu(contextGang)
end

local function setVehicles(garage)
    local key = garage.index
    local value = garage.value

    local vehicles = pr_lib.framework.GetVehiclesByHash()

    local options = {}
    for k, v in pairs(vehicles) do
        options[#options + 1] = {
            label = v.name,
            value = v.model
        }
    end

    if value.vehicles then
        for k, v in pairs(value.vehicles) do
            for k2, v2 in pairs(options) do
                if v == v2.value then
                    options[k2].selected = true
                end
            end
        end
    end

    for k, v in pairs(options) do
        if v.selected then
            options[k].icon = "check"
        end
    end

    table.sort(options, function(a, b) return a.label < b.label end)

    if not value.vehicles then value.vehicles = {} end

    local input = admin.inputDialog("Carros da Garagem", {
        { type = "multi-select", label = 'Lista', placeholder = 'Selecionar', options = options, default = value.vehicles ,searchable = true, required = false }
    })

    if input then
        if not value.vehicles then value.vehicles = {} end
        value.vehicles = input[1] or {}
        admin.zones()[key].vehicles = value.vehicles
        admin.notify("Lista de Veículos alterada com sucesso!", "success", 10000)
        if not admin.save() then return end
    end
    returnToContext(garage.returnMenu)
end

local function configureParkingMeters(args)
    GarageParkingEditor.configure(args.k, admin)
    if not admin.save() then return end
    returnToContext(args.returnMenu)
end

local function editGarageSettings(args)
    local k = args.k
    local v = args.v

    local function reopenSettings()
        editGarageSettings({ k = k, v = admin.zones()[k], parentMenu = args.parentMenu })
    end

    local context = {
        id = "rhd:edit_settings_" .. k,
        title = "Configurações: " .. k,
        menu = args.parentMenu or "rhd:action_garage",
        options = {
            {
                title = "Garagem de Apreensão (Impound): " .. (v.impound and "ATIVADO" or "DESATIVADO"),
                icon = "building-shield",
                onSelect = function()
                    admin.zones()[k].impound = not v.impound
                    if not admin.save() then return end
                    reopenSettings()
                    admin.notify("Configuração de apreensão alterada!", "success")
                end
            },
            {
                title = "Garagem Compartilhada: " .. (v.shared and "ATIVADO" or "DESATIVADO"),
                icon = "people-arrows",
                onSelect = function()
                    admin.zones()[k].shared = not v.shared
                    if not admin.save() then return end
                    reopenSettings()
                    admin.notify("Configuração de compartilhamento alterada!", "success")
                end
            },
            {
                title = "Persistir Veículos: " .. (v.persist and "ATIVADO" or "DESATIVADO"),
                icon = "recycle",
                onSelect = function()
                    local newPersist = not v.persist
                    admin.zones()[k].persist = newPersist
                    if newPersist then
                        admin.zones()[k].interaction = nil
                        notifyPersistentOpeningIgnored()
                    end
                    if not admin.save() then return end
                    reopenSettings()
                    admin.notify("Configuração de persistência alterada!", "success")
                end
            },
            {
                title = 'Retorno automatico ao estacionamento',
                icon = 'bi bi-clock-history',
                disabled = not v.persist,
                description = 'Prazo apos destrancar sem sair: '..tostring(v.persistenceCooldownSeconds or (v.parking and v.parking.exitCooldownSeconds) or 120)..' segundos.',
                onSelect = function()
                    local input=admin.inputDialog('Retorno da persistencia',{
                        {type='number',label='Prazo apos destrancar (segundos)',required=true,min=10,max=86400,
                            default=v.persistenceCooldownSeconds or (v.parking and v.parking.exitCooldownSeconds) or 120,
                            description='Volta a estacionado somente se continuar parado no local; nao ativa cobranca.'}
                    })
                    if input then
                        admin.zones()[k].persistenceCooldownSeconds=input[1]
                        if not admin.save() then return end
                    end
                    reopenSettings()
                end
            },
            {
                title = 'Parquimetros',
                icon = 'square-parking',
                disabled = not v.persist,
                description = v.persist and 'Configure a cobranca, os modelos e os parquimetros desta garagem.'
                    or 'Ative a persistencia de veiculos antes de usar parquimetros.',
                onSelect = function()
                    configureParkingMeters({ k = k, returnMenu = 'rhd:edit_settings_' .. k })
                end,
            },
            {
                title = "Categorias de Veículos",
                icon = "tags",
                description = "Defina quais tipos de veículos podem ser estacionados aqui.",
                onSelect = function()
                    local currentTypes = {}
                    if type(v.type) == "table" then
                        for _, val in ipairs(v.type) do
                            currentTypes[val] = true
                        end
                    elseif type(v.type) == "string" then
                        currentTypes[v.type] = true
                    end

                    local typeOptions = {
                        { value = "car", label = "Carros" },
                        { value = "boat", label = "Barcos" },
                        { value = "helicopter", label = "Helicópteros" },
                        { value = "planes", label = "Aviões" },
                        { value = "motorcycle", label = "Motocicletas" },
                        { value = "cycles", label = "Bicicletas" }
                    }

                    local input = admin.inputDialog("Editar Categorias de Veículos", {
                        { type = "multi-select", label = "Categorias Permitidas", options = typeOptions, default = type(v.type) == "table" and v.type or {v.type}, required = true }
                    })

                    if input and input[1] then
                        admin.zones()[k].type = input[1]
                        if not admin.save() then return end
                        admin.notify("Categorias de veículos atualizadas!", "success")
                    end
                    reopenSettings()
                end
            },
            {
                title = "Método de Abertura",
                icon = "door-open",
                description = "Como os jogadores abrem ou interagem com esta garagem.",
                onSelect = function()
                    if v.persist or (v.ipl and v.ipl.enabled) then
                        admin.zones()[k].interaction = nil
                        if not admin.save() then return end
                        notifyPersistentOpeningIgnored()
                        reopenSettings()
                        return
                    end

                    local currentMethod = "keypressed"
                    if type(v.interaction) == "table" then
                        currentMethod = "targetped"
                    else
                        currentMethod = v.interaction or "keypressed"
                    end

                    local input = admin.inputDialog("Método de Abertura", {
                        { type = "select", label = "Escolha o método", options = {
                            { value = "radial", label = "Usando Radial Menu" },
                            { value = "keypressed", label = "Usando Tecla E" },
                            { value = "targetped", label = "Usando NPC com Target" }
                        }, default = currentMethod, required = true }
                    })

                    if input and input[1] then
                        local newMethod = input[1]
                        if newMethod == "targetped" then
                            local spawnedPedCoords = admin.world(pedcreator.start, v.zones)
                            if spawnedPedCoords then
                                admin.zones()[k].interaction = spawnedPedCoords
                                if not admin.save() then return end
                                admin.notify("Método de abertura atualizado para NPC!", "success")
                            else
                                admin.notify("Criação de NPC cancelada.", "error")
                            end
                        else
                            admin.zones()[k].interaction = newMethod
                            if not admin.save() then return end
                            admin.notify("Método de abertura atualizado com sucesso!", "success")
                        end
                    end
                    reopenSettings()
                end
            }
        }
    }
    admin.menu(context)
end

local function openGarageLocationMenu(self)
    if self.isIpl then
        iplOptions({ k = self.k, v = self.v })
        return
    end

    local contextId = "rhd:garage_location_" .. self.k
    admin.menu({
        id = contextId,
        title = "Localizacao: " .. self.k,
        menu = "rhd:action_garage",
        options = {
            {
                title = "Editar Area da Garagem",
                icon = "draw-polygon",
                description = "Refaz a PolyZone usada por esta garagem.",
                onSelect = changeLocation,
                args = { label = self.k, k = self.k, v = self.v, returnMenu = contextId }
            }
        }
    })
end

local function teleportToStoredGarageVehicle(self)
    teleportToIplPoint(self)
    if self.persistent and self.garage then
        TriggerServerEvent('forge_garage:server:enterPersistentZone', self.garage)
    end
end

local listStoredGarageVehicles

local function pullStoredGarageVehicle(self)
    admin.run(function()
        local ped = GarageBridge.cache.ped
        local position = GetOffsetFromEntityInWorldCoords(ped, 0.0, 4.0, 0.5)
        local target = {
            x = position.x,
            y = position.y,
            z = position.z,
            w = GetEntityHeading(ped),
        }

        local response = admin.await(
            'forge_garage:cb_server:adminPullGarageVehicle',
            false,
            self.garage,
            self.plate,
            target
        )

        if not response or response.success ~= true then
            local reason = response and response.reason or "unknown_error"
            admin.notify("Nao foi possivel puxar o veiculo: " .. reason, "error", 8000)
            returnToContext(self.returnMenu)
            return
        end

        local vehicle = NetworkGetEntityFromNetworkId(response.netId or 0)
        local expires = GetGameTimer() + 3000
        while (not vehicle or vehicle == 0 or not DoesEntityExist(vehicle)) and GetGameTimer() < expires do
            Wait(25)
            vehicle = NetworkGetEntityFromNetworkId(response.netId or 0)
        end

        if vehicle and vehicle ~= 0 and DoesEntityExist(vehicle) then
            local expectedPlate = response.displayPlate or response.plate
            if expectedPlate then
                SetVehicleNumberPlateText(vehicle, expectedPlate)
                Entity(vehicle).state:set('plate', response.plate or expectedPlate, true)
                CreateThread(function()
                    for _ = 1, 8 do
                        Wait(100)
                        if not DoesEntityExist(vehicle) then return end
                        SetVehicleNumberPlateText(vehicle, expectedPlate)
                    end
                end)
            end
            SetVehicleOnGroundProperly(vehicle)
        end

        admin.notify(
            response.reused and "Veiculo persistente retirado do bucket." or "Veiculo retirado da garagem.",
            "success"
        )

        listStoredGarageVehicles({
            k = self.garage,
            v = self.garageData,
            parentMenu = self.parentMenu,
            label = self.listLabel,
        })
    end)
end

local function openStoredGarageVehicleActions(self)
    local vehicle = self.vehicle
    local contextId = ("rhd:stored_vehicle_%s_%s"):format(
        tostring(self.garage):gsub("[^%w]", "_"),
        tostring(vehicle.plate or "unknown"):gsub("[^%w]", "_")
    )
    local coords = vehicle.coords
    local teleportCoords = coords and vec4(
        tonumber(coords.x) or 0.0,
        tonumber(coords.y) or 0.0,
        tonumber(coords.z) or 0.0,
        tonumber(coords.w or coords.h) or 0.0
    ) or nil
    local ipl = self.garageData and self.garageData.ipl
    local isIpl = ipl and ipl.enabled

    admin.menu({
        id = contextId,
        title = vehicle.label or vehicle.vehicle or vehicle.plate or "Veiculo",
        menu = self.returnMenu,
        options = {
            {
                title = "Teleportar ate o veiculo",
                icon = "location-dot",
                description = teleportCoords and "Vai ate a posicao salva ou renderizada." or "Este veiculo nao possui posicao salva.",
                disabled = teleportCoords == nil,
                onSelect = teleportToStoredGarageVehicle,
                args = {
                    garage = self.garage,
                    persistent = self.garageData and self.garageData.persist == true,
                    coords = teleportCoords,
                    bucket = isIpl and (ipl.bucket or 0) or 0,
                    ipl = isIpl and ipl.model or nil,
                    unloadIpl = not isIpl,
                    returnMenu = contextId,
                },
            },
            {
                title = "Puxar veiculo",
                icon = "truck-ramp-box",
                description = "Remove da garagem, reutiliza a entidade existente e coloca na sua frente.",
                onSelect = pullStoredGarageVehicle,
                args = {
                    garage = self.garage,
                    garageData = self.garageData,
                    plate = vehicle.plate,
                    returnMenu = contextId,
                    parentMenu = self.parentMenu,
                    listLabel = self.listLabel,
                },
            },
        },
    })
end

listStoredGarageVehicles = function(self)
    admin.run(function()
        local response = admin.await(
            'forge_garage:cb_server:getPersistentGarageVehicles',
            false,
            self.k
        )

        if not response or response.allowed ~= true then
            admin.notify("Acesso administrativo negado.", "error")
            returnToContext(self.parentMenu)
            return
        end

        local contextId = "rhd:stored_vehicles_" .. self.k
        local vehicles = response.vehicles or {}
        local options = {}

        if #vehicles == 0 then
            options[1] = {
                title = "Nenhum veiculo estacionado",
                icon = "circle-info",
                description = "Banco de dados sem veiculos guardados nesta garagem.",
                disabled = true,
            }
        end

        for i = 1, #vehicles do
            local vehicle = vehicles[i]
            local databaseStatus = vehicle.state == 1 and "Guardado"
                or vehicle.state == 2 and "Apreendido"
                or "Fora da garagem"
            local runtimeStatus = vehicle.rendered and "Renderizado"
                or vehicle.spawned and "Entidade em bucket privado"
                or "Somente no banco"
            local status = databaseStatus .. " | " .. runtimeStatus
            local runtime = vehicle.spawned
                and (" | NetID: %s | Bucket: %s/%s"):format(
                    vehicle.netId or "?",
                    vehicle.bucket or "?",
                    vehicle.expectedBucket or "?"
                )
                or ""

            options[#options + 1] = {
                title = vehicle.label or vehicle.vehicle or ("Veiculo " .. i),
                icon = vehicle.rendered and "car" or vehicle.spawned and "archive" or "database",
                description = ("Placa: %s | %s%s"):format(vehicle.plate or "?", status, runtime),
                onSelect = openStoredGarageVehicleActions,
                args = {
                    garage = self.k,
                    garageData = self.v,
                    vehicle = vehicle,
                    returnMenu = contextId,
                    parentMenu = self.parentMenu,
                    listLabel = self.label,
                },
            }
        end

        admin.menu({
            id = contextId,
            title = ("Veiculos: %s (%s)"):format(self.label or self.k, #vehicles),
            menu = self.parentMenu,
            options = options,
        })
    end)
end
local function openGarageVehicleMenu(self)
    local contextId = "rhd:garage_vehicles_" .. self.k
    local options = {}

    options[#options + 1] = {
        title = "Veiculos da Garagem",
        icon = "list",
        description = "Lista todos os registros associados a esta garagem.",
        onSelect = listStoredGarageVehicles,
        args = { k = self.k, v = self.v, label = self.k, parentMenu = contextId },
    }

    options[#options + 1] = {
        title = "Veiculos fora de garagem",
        icon = "car-side",
        description = "Lista veiculos marcados como fora e permite puxa-los.",
        onSelect = listStoredGarageVehicles,
        args = { k = "__outside__", label = "Fora de Garagem", parentMenu = contextId },
    }

    options[#options + 1] = {
        title = self.isIpl and "Vagas IPL" or "Locais de Spawn",
        icon = self.isIpl and "square-parking" or "location-dot",
        description = self.isIpl and "Crie e visualize as vagas internas." or "Configure os pontos de spawn da garagem.",
        onSelect = self.isIpl and listIplParkingSpots or setspawnpoint,
        args = { k = self.k, v = self.v, parentMenu = contextId, returnMenu = contextId },
    }

    options[#options + 1] = {
        title = "Definir Veiculos",
        icon = "car",
        description = "Gerencia os modelos permitidos nesta garagem.",
        onSelect = setVehicles,
        args = { index = self.k, value = self.v, returnMenu = contextId },
    }

    admin.menu({
        id = contextId,
        title = "Vagas e Veiculos: " .. self.k,
        menu = "rhd:action_garage",
        options = options,
    })
end

local function openGarageConfigurationMenu(self)
    local contextId = "rhd:garage_config_" .. self.k
    admin.menu({
        id = contextId,
        title = "Configuracoes: " .. self.k,
        menu = "rhd:action_garage",
        options = {
            {
                title = GarageBridge.locale("context.admin.blip_setting"),
                icon = "map",
                onSelect = setBlip,
                args = { k = self.k, v = self.v, parentMenu = contextId }
            },
            {
                title = GarageBridge.locale("context.admin.options_changelabel"),
                icon = "pen-to-square",
                onSelect = changeGarageLabel,
                args = { k = self.k, v = self.v, returnMenu = contextId }
            },
            {
                title = "Regras da Garagem",
                icon = "sliders",
                description = "Tipo, persistencia, categorias e metodo de interacao.",
                onSelect = editGarageSettings,
                args = { k = self.k, v = self.v, parentMenu = contextId }
            }
        }
    })
end

local function openGaragePermissionsMenu(self)
    local contextId = "rhd:garage_permissions_" .. self.k
    local options = {}

    if not self.v.impound and not self.v.gang then
        options[#options + 1] = {
            title = GarageBridge.locale("context.admin.job_title"),
            icon = "briefcase",
            onSelect = jobOptions,
            args = { k = self.k, v = self.v, parentMenu = contextId }
        }
    end

    if not self.v.impound and not self.v.job then
        options[#options + 1] = {
            title = GarageBridge.locale("context.admin.gang_title"),
            icon = "users",
            onSelect = gangOptions,
            args = { k = self.k, v = self.v, parentMenu = contextId }
        }
    end

    if #options == 0 then
        options[1] = {
            title = "Nenhuma permissao compativel",
            icon = "circle-info",
            disabled = true
        }
    end

    admin.menu({
        id = contextId,
        title = "Permissoes: " .. self.k,
        menu = "rhd:action_garage",
        options = options
    })
end

local function openGarageAdminMenu(self)
    local contextId = "rhd:garage_admin_" .. self.k
    local location = self.isIpl
        and self.v.ipl and ((self.v.ipl.entries and self.v.ipl.entries[1] and self.v.ipl.entries[1].coords) or self.v.ipl.entry)
        or self.v.zones and self.v.zones.points and self.v.zones.points[1]

    admin.menu({
        id = contextId,
        title = "Acoes Administrativas: " .. self.k,
        menu = "rhd:action_garage",
        options = {
            {
                title = GarageBridge.locale("context.admin.tptoloc"),
                icon = "location-dot",
                onSelect = self.isIpl and teleportToIplPoint or teleportToLocation,
                args = self.isIpl
                    and { coords = location, bucket = 0, unloadIpl = true, returnMenu = contextId }
                    or { coords = location, returnMenu = contextId }
            },
            {
                title = GarageBridge.locale("context.admin.options_delete"),
                icon = "trash",
                onSelect = delete,
                args = { label = self.k, returnMenu = "rhd:list_garage" }
            }
        }
    })
end

local function openGarageActionsMenu(self)
    admin.menu({
        id = "rhd:action_garage",
        title = self.k,
        menu = "rhd:list_garage",
        options = {
            {
                title = self.isIpl and "IPL, Acessos e Elevadores" or "Area e Acesso",
                icon = self.isIpl and "building" or "draw-polygon",
                description = self.isIpl and "Modelo, entradas, elevadores, vagas e previews." or "Localizacao e area da PolyZone.",
                onSelect = openGarageLocationMenu,
                args = { k = self.k, v = self.v, isIpl = self.isIpl }
            },
            {
                title = "Vagas e Veiculos",
                icon = "car",
                description = "Pontos de estacionamento e modelos permitidos.",
                onSelect = openGarageVehicleMenu,
                args = { k = self.k, v = self.v, isIpl = self.isIpl }
            },
            {
                title = "Configuracoes",
                icon = "sliders",
                description = "Blip, rotulo e regras gerais da garagem.",
                onSelect = openGarageConfigurationMenu,
                args = { k = self.k, v = self.v }
            },
            {
                title = "Permissoes",
                icon = "user-shield",
                description = "Acessos por trabalho ou gangue.",
                onSelect = openGaragePermissionsMenu,
                args = { k = self.k, v = self.v }
            },
            {
                title = "Acoes Administrativas",
                icon = "screwdriver-wrench",
                description = "Teleportar para a garagem ou deletar o cadastro.",
                onSelect = openGarageAdminMenu,
                args = { k = self.k, v = self.v, isIpl = self.isIpl }
            }
        }
    })

    return true
end

listGarage = function(parentMenu, parentResource)
    if type(parentMenu) == 'string' and parentMenu ~= '' then
        garageParentMenu = parentMenu
        garageParentResource = parentResource or GetInvokingResource()
        if garageParentResource == GetCurrentResourceName() then
            garageParentResource = nil
        end
    end

    local context = {
        id = 'rhd:list_garage',
        title = GarageBridge.locale("context.admin.listgarage_title"),
        menu = garageParentMenu or 'menu_gerencial',
        menuResource = garageParentMenu and garageParentResource or nil,
        options = {
            {
                title = GarageBridge.locale('context.admin.addnewgarage'),
                icon = 'plus',
                onSelect = createGarageIpl
            }
        }
    }

    for k, v in pairs(admin.zones()) do
        local isIpl = v.ipl and v.ipl.enabled
        context.options[#context.options + 1] = {
            title = k,
            icon = isIpl and "building" or "warehouse",
            description = GarageBridge.locale("context.admin.listgarage_description", v.impound and "Impound" or v.shared and "Shared" or "Public", utils.garageType(v.type)),
            onSelect = function ()
                if openGarageActionsMenu({ k = k, v = v, isIpl = isIpl }) then return end

                local context2 = {
                    id = "rhd:action_garage",
                    title = k,
                    menu = "rhd:list_garage",
                    onBack = function()

                    end,
                    options = {
                        {
                            title = GarageBridge.locale("context.admin.options_delete"),
                            icon = "trash",
                            onSelect = delete,
                            args = {
                                label = k,
                                returnMenu = "rhd:list_garage"
                            }
                        },
                        {
                            title = GarageBridge.locale("context.admin.blip_setting"),
                            icon = "map",
                            onSelect = setBlip,
                            args = {
                                k = k,
                                v = v,
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = isIpl and "Configurar Entrada/Saida IPL" or GarageBridge.locale("context.admin.options_changelocation"),
                            icon = "location-dot",
                            onSelect = isIpl and iplOptions or changeLocation,
                            args = {
                                label = k,
                                k = k,
                                v = v,
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = GarageBridge.locale("context.admin.tptoloc"),
                            icon = "location-dot",
                            onSelect = teleportToLocation,
                            args = {
                                coords = isIpl and v.ipl and ((v.ipl.entries and v.ipl.entries[1] and v.ipl.entries[1].coords) or v.ipl.entry) or v.zones and v.zones.points and v.zones.points[1],
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = GarageBridge.locale("context.admin.options_changelabel"),
                            icon = "pen-to-square",
                            onSelect = changeGarageLabel,
                            args = {
                                k = k,
                                v = v,
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = isIpl and "Vagas IPL" or "Locais de Spawn",
                            icon = isIpl and "square-parking" or "location-dot",
                            onSelect = isIpl and listIplParkingSpots or setspawnpoint,
                            args = {
                                k = k,
                                v = v,
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = "Definir Veículos",
                            icon = "car",
                            onSelect = setVehicles,
                            args = {
                                index = k,
                                value = v,
                                returnMenu = "rhd:action_garage"
                            }
                        },
                        {
                            title = "Editar Configurações",
                            icon = "sliders",
                            description = "Altere o tipo, persistência, categorias e método de interação da garagem.",
                            onSelect = editGarageSettings,
                            args = {
                                k = k,
                                v = v
                            }
                        }
                    }
                }

                if not v.impound and not v.gang then
                    context2.options[#context2.options+1] = {
                        title = GarageBridge.locale("context.admin.job_title"),
                        icon = "briefcase",
                        onSelect = jobOptions,
                        args = {
                            k = k,
                            v = v
                        }
                    }
                end

                if not v.impound and not v.job then
                    context2.options[#context2.options+1] = {
                        title = GarageBridge.locale("context.admin.gang_title"),
                        icon = "users",
                        onSelect = gangOptions,
                        args = {
                            k = k,
                            v = v
                        }
                    }
                end
                admin.menu(context2)
            end
        }
    end
    admin.menu(context)
end

local playerLoaded = false

RegisterNetEvent('QBCore:Client:OnPlayerLoaded', function()
    playerLoaded = true
    gzf.refresh()
    GarageBridge.print.info("Garage data has been successfully loaded (OnPlayerLoaded)")
end)

RegisterNetEvent('QBCore:Client:OnPlayerUnload', function()
    playerLoaded = false
end)

CreateThread(function ()
    while not pr_lib.framework.IsPlayerLoaded() do
        Wait(1000)
    end
    playerLoaded = true
    gzf.refresh()
    GarageBridge.print.info("Garage data has been successfully loaded")
end)

RegisterNetEvent('forge_garage:client:syncConfig', function(newconfig)
    GarageZone = newconfig
    gzf.refresh()
end)

admin.bindOpen(function() listGarage() end)

RegisterNetEvent("forge_garage:client:garagelist", function(parentMenu, parentResource)
    local caller = GetInvokingResource()
    if admin.hosted() or not GarageBridge.callback.await('forge_garage:admin:canOpen', false) or admin.hosted() then return end
    parentResource = parentResource or caller
    garageParentMenu = nil
    garageParentResource = nil
    listGarage(parentMenu, parentResource)
end)
