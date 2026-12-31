local firedShots = 0
local lastSentAt = 0

local function formatStats(row)
    return ('Kills: %d | Tode: %d | Assists: %d | Kopfschüsse: %d | Trefferquote: %s%%'):format(
        row.kills,
        row.deaths,
        row.assists,
        row.headshots,
        row.accuracy or 0
    )
end

local function sendShotBatch()
    if firedShots <= 0 then return end
    TriggerServerEvent('pvp_stats:server:shotsFired', firedShots)
    firedShots = 0
end

CreateThread(function()
    while true do
        if IsPedShooting(cache.ped) then
            firedShots += 1
        end

        local now = GetGameTimer()
        if now - lastSentAt >= 5000 then
            lastSentAt = now
            sendShotBatch()
        end

        Wait(0)
    end
end)

AddEventHandler('gameEventTriggered', function(eventName, eventData)
    if eventName ~= 'CEventNetworkEntityDamage' then return end

    local victim = eventData[1]
    local attacker = eventData[2]
    if attacker ~= cache.ped then return end
    if not IsEntityAPed(victim) or not IsPedAPlayer(victim) then return end

    local victimPlayer = NetworkGetPlayerIndexFromPed(victim)
    if victimPlayer == -1 then return end
    local victimSrc = GetPlayerServerId(victimPlayer)
    if not victimSrc or victimSrc <= 0 then return end

    local _, lastBone = GetPedLastDamageBone(victim)
    local isHeadshot = lastBone == 31085 or lastBone == 31086
    TriggerServerEvent('pvp_stats:server:registerHit', victimSrc, isHeadshot)
end)

RegisterNetEvent('pvp_stats:client:killfeed', function(data)
    if not data then return end
    local icon = data.headshot and 'HS' or 'KILL'
    TriggerEvent('chat:addMessage', {
        color = { 220, 80, 80 },
        args = { 'PVP', ('[%s] %s -> %s'):format(icon, data.killer or 'Unknown', data.victim or 'Unknown') }
    })
end)

RegisterCommand('pvpranks', function()
    local rows = lib.callback.await('pvp_stats:server:getLeaderboard', false, 10)
    if not rows then return end

    local options = {}
    for i = 1, #rows do
        local row = rows[i]
        options[#options + 1] = {
            title = ('#%d %s'):format(i, row.citizenid),
            description = formatStats(row)
        }
    end

    lib.registerContext({
        id = 'pvp_ranks_top10',
        title = 'PvP Ranks',
        options = options
    })
    lib.showContext('pvp_ranks_top10')
end, false)

RegisterCommand('pvpstats', function()
    local row = lib.callback.await('pvp_stats:server:getPlayerStats', false)
    if not row then return end
    exports['nd-pvp-bridge']:Notify(formatStats(row), 'inform')
end, false)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= cache.resource then return end
    sendShotBatch()
end)
