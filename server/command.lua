GarageAdmin.addCommand(GarageBridge.locale('command.admin.garagelist'), {
    help = GarageBridge.locale('command.admin.garagelistHelp'),
}, function(source)
    if source > 0 then TriggerClientEvent('forge_garage:client:garagelist', source) end
end)
