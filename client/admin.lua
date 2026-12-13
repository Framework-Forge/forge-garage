GarageAdminMenu = {}

local admin = GarageAdminMenu
local root = 'forge-garage:admin'
local rootMenu = 'rhd:list_garage'
local host, draft, section, openMenu
local nativeActions = 0

local function nativeAction(fn, ...)
    nativeActions = nativeActions + 1
    local ok, result = pcall(fn, ...)
    nativeActions = nativeActions - 1
    if not ok then error(result, 0) end
    return result
end

function admin.hosted()
    return host and host.active()
end

local function menuId(id)
    if id == rootMenu then return root end
    return id and root .. ':' .. id or nil
end

function admin.menu(data)
    if not admin.hosted() then
        for _, option in ipairs(data.options) do
            local select = option.onSelect
            if select then
                option.onSelect = function(...)
                    if not admin.hosted() then return nativeAction(select, ...) end
                end
            end
        end
        return utils.createMenu(data)
    end
    section = data.title
    local parent = data.id ~= rootMenu and menuId(data.menu) or nil
    data.id, data.menu, data.menuResource = menuId(data.id), parent, nil
    for _, option in ipairs(data.options) do option.menu = menuId(option.menu) end
    host.registerContext(data)
    host.showContext(data.id)
end

function admin.showContext(id)
    if admin.hosted() then return host.showContext(menuId(id)) end
    CreateThread(function()
        Wait(0)
        pr_lib.showContext(id)
    end)
end

function admin.inputDialog(...)
    if admin.hosted() then return host.inputDialog(...) end
    return pr_lib.inputDialog(...)
end

function admin.alertDialog(...)
    if admin.hosted() then return host.alertDialog(...) end
    return pr_lib.alertDialog(...)
end

function admin.notify(message, severity, duration)
    if admin.hosted() and host.notify(message, severity) then return end
    utils.notify(message, severity, duration)
end

function admin.world(fn, ...)
    if admin.hosted() then return host.world(fn, ...) end
    return fn(...)
end

function admin.tool(start, finish)
    if not admin.hosted() then
        nativeActions = nativeActions + 1
        local pending = true
        local function complete(...)
            if not pending then return end
            pending = false
            nativeActions = nativeActions - 1
            return nativeAction(finish, ...)
        end
        local ok, started = pcall(start, complete)
        if pending and (not ok or not started) then
            pending = false
            nativeActions = nativeActions - 1
        end
        if not ok then error(started, 0) end
        return started
    end
    local function place()
        local pending = promise.new()
        if not start(function(...) pending:resolve(table.pack(...)) end) then return end
        return Citizen.Await(pending)
    end
    local result = host.world(place)
    if not result or not host.session() then return false end
    finish(table.unpack(result, 1, result.n))
    return true
end

function admin.run(fn)
    if admin.hosted() then return fn() end
    CreateThread(function()
        if not admin.hosted() then nativeAction(fn) end
    end)
end

local function request(operation, ...)
    local session = host.session()
    if not session then return end
    return GarageBridge.callback.await('forge_garage:admin:boss', false, session, operation, ...)
end

local function loadDraft()
    local result = request('load')
    if not result or not result.success or not host.session() then return false end
    draft = result.garages
    return true
end

function admin.await(name, delay, ...)
    if admin.hosted() then return request(name, ...) end
    return GarageBridge.callback.await(name, delay, ...)
end

function admin.zones()
    if admin.hosted() then return draft end
    return GarageZone
end

function admin.save()
    if not admin.hosted() then
        gzf.save(GarageZone)
        return true
    end
    local result = request('save', draft, section)
    if result and result.success then return true end
    admin.notify(result and result.message or 'Não foi possível salvar as garagens.', 'error')
    if loadDraft() then openMenu() end
    return false
end

function admin.bindOpen(fn)
    openMenu = fn
end

assert(pr_lib.addExports('ForgeBossContext', function(packet, publish)
    if GetInvokingResource() ~= 'forge-boss' or type(packet) ~= 'table' then return { error = 'no_permission' } end
    if packet.op == 'open' and nativeActions > 0 then return { error = 'rate_limited' } end
    if not host then
        local create = pr_lib.load('@forge-boss/context_adapter', nil, true)
        if not create then return { error = 'plugin_unavailable' } end
        host = create(root, function()
            if loadDraft() then openMenu() end
        end)
    end
    return host.handle(packet, publish)
end))
