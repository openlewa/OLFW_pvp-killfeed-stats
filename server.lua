local playerCitizen = {}
local recentDamage = {}

local function getPlayer(src)
    return exports['nd-pvp-bridge']:GetPlayer(src)
end

local function getCitizenId(src)
    local player = getPlayer(src)
    if player then
        local citizenid = tostring(player.id)
        playerCitizen[src] = citizenid
        return citizenid
    end

    return playerCitizen[src]
end

local function ensureStatsRow(citizenid)
    if not citizenid then return end
    MySQL.insert.await([[
        INSERT INTO pvp_player_stats (citizenid)
        VALUES (?)
        ON DUPLICATE KEY UPDATE citizenid = VALUES(citizenid)
    ]], { citizenid })
end

local function addStats(citizenid, delta)
    if not citizenid then return end
    ensureStatsRow(citizenid)

    MySQL.update.await([[
        UPDATE pvp_player_stats
        SET
            kills = kills + ?,
            deaths = deaths + ?,
            assists = assists + ?,
            headshots = headshots + ?,
            shots_fired = shots_fired + ?,
            shots_hit = shots_hit + ?
        WHERE citizenid = ?
    ]], {
        delta.kills or 0,
        delta.deaths or 0,
        delta.assists or 0,
        delta.headshots or 0,
        delta.shots_fired or 0,
        delta.shots_hit or 0,
        citizenid
    })
end

local function addDamageTag(attacker, victim, isHeadshot)
    local stamp = os.time()
    recentDamage[victim] = recentDamage[victim] or {}
    recentDamage[victim][attacker] = {
        time = stamp,
        headshot = isHeadshot == true
    }
end

local function pullAssists(victim, killer)
    local tags = recentDamage[victim]
    recentDamage[victim] = nil
    if not tags then return {} end

    local assists = {}
    local current = os.time()
    for attacker, data in pairs(tags) do
        if attacker ~= killer and GetPlayerPing(attacker) > 0 and (current - data.time) <= Config.AssistWindowSeconds then
            assists[#assists + 1] = attacker
        end
    end

    return assists
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS pvp_player_stats (
            citizenid VARCHAR(50) NOT NULL PRIMARY KEY,
            kills INT NOT NULL DEFAULT 0,
            deaths INT NOT NULL DEFAULT 0,
            assists INT NOT NULL DEFAULT 0,
            headshots INT NOT NULL DEFAULT 0,
            shots_fired INT NOT NULL DEFAULT 0,
            shots_hit INT NOT NULL DEFAULT 0,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        )
    ]])
end)

AddEventHandler('ND:characterLoaded', function(player)
    local src = player.source
    local citizenid = tostring(player.id)
    playerCitizen[src] = citizenid
    ensureStatsRow(citizenid)
end)

RegisterNetEvent('pvp_stats:server:shotsFired', function(count)
    local src = source
    count = tonumber(count) or 0
    if count <= 0 then return end

    addStats(getCitizenId(src), { shots_fired = count })
end)

RegisterNetEvent('pvp_stats:server:registerHit', function(victimSrc, isHeadshot)
    local attacker = source
    victimSrc = tonumber(victimSrc)
    if not victimSrc or victimSrc <= 0 or attacker == victimSrc then return end

    addStats(getCitizenId(attacker), {
        shots_hit = 1,
        headshots = isHeadshot and 1 or 0
    })
    addDamageTag(attacker, victimSrc, isHeadshot)

    TriggerEvent('pvp_combat:server:tagCombat', victimSrc)
end)

AddEventHandler('baseevents:onPlayerKilled', function(killedBy, data)
    local victim = source
    local killer = tonumber(killedBy)
    if not killer or killer <= 0 or killer == victim then return end

    local victimCid = getCitizenId(victim)
    local killerCid = getCitizenId(killer)

    local killerTag = recentDamage[victim] and recentDamage[victim][killer]
    local isHeadshot = killerTag and killerTag.headshot == true or false

    addStats(victimCid, { deaths = 1 })
    addStats(killerCid, { kills = 1 })

    local assists = pullAssists(victim, killer)
    for _, assister in ipairs(assists) do
        addStats(getCitizenId(assister), { assists = 1 })
    end

    TriggerClientEvent('pvp_stats:client:killfeed', -1, {
        killer = GetPlayerName(killer) or ('ID %d'):format(killer),
        victim = GetPlayerName(victim) or ('ID %d'):format(victim),
        headshot = isHeadshot,
        weapon = data and data.weaponhash or 0
    })
end)

lib.callback.register('pvp_stats:server:getLeaderboard', function(_, limit)
    limit = tonumber(limit) or Config.LeaderboardLimit
    if limit < 1 then limit = 1 end
    if limit > 100 then limit = 100 end

    return MySQL.query.await([[
        SELECT
            citizenid,
            kills,
            deaths,
            assists,
            headshots,
            shots_fired,
            shots_hit,
            ROUND((shots_hit / NULLIF(shots_fired, 0)) * 100, 2) AS accuracy
        FROM pvp_player_stats
        ORDER BY kills DESC, assists DESC
        LIMIT ?
    ]], { limit })
end)

lib.callback.register('pvp_stats:server:getPlayerStats', function(source)
    local citizenid = getCitizenId(source)
    if not citizenid then return nil end

    ensureStatsRow(citizenid)
    return MySQL.single.await([[
        SELECT
            citizenid,
            kills,
            deaths,
            assists,
            headshots,
            shots_fired,
            shots_hit,
            ROUND((shots_hit / NULLIF(shots_fired, 0)) * 100, 2) AS accuracy
        FROM pvp_player_stats
        WHERE citizenid = ?
    ]], { citizenid })
end)

AddEventHandler('playerDropped', function()
    local src = source
    playerCitizen[src] = nil
    recentDamage[src] = nil

    for victim, tags in pairs(recentDamage) do
        tags[src] = nil
        if not next(tags) then
            recentDamage[victim] = nil
        end
    end
end)
