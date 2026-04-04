local state = {
    inVehicle = false,
    veh = 0,
    ped = 0,
    lastBodyHealth = 1000.0,
    lastEngineHealth = 1000.0,
    lastSpeed = 0.0,
    lastVelocity = vector3(0.0, 0.0, 0.0),
    airborneSince = nil,
    queuedExplosion = {},
    fireStage = {},
    tyreProgressive = {},
    lastInstabilityTick = 0,
    powerMods = {},
    baseSteerLockByModel = {},
    speedLimitByHash = {},
    lastFrontVeh = 0,
}

local KMH = 3.6

local function toKmh(ms)
    return ms * KMH
end

local function clamp(v, minV, maxV)
    if v < minV then return minV end
    if v > maxV then return maxV end
    return v
end

local function randBetween(a, b)
    return math.random() * (b - a) + a
end

local function drawDebug(msg)
    if not Config.Debug or not Config.DebugUi.DrawText then return end
    SetTextFont(4)
    SetTextScale(Config.DebugUi.Scale, Config.DebugUi.Scale)
    SetTextColour(255, 255, 255, 215)
    SetTextOutline()
    BeginTextCommandDisplayText('STRING')
    AddTextComponentSubstringPlayerName(msg)
    EndTextCommandDisplayText(Config.DebugUi.Position.x, Config.DebugUi.Position.y)
end

local function getVehicleMaxKmh(veh)
    local modelHash = GetEntityModel(veh)
    local custom = state.speedLimitByHash[modelHash]
    if custom then
        return custom
    end

    local byHashText = Config.SpeedLimiter.MaxByModelKmh[tostring(modelHash)]
    if byHashText then
        state.speedLimitByHash[modelHash] = byHashText
        return byHashText
    end

    local modelName = string.lower(GetDisplayNameFromVehicleModel(modelHash) or '')
    local byName = Config.SpeedLimiter.MaxByModelKmh[modelName]
    if byName then
        state.speedLimitByHash[modelHash] = byName
        return byName
    end

    return Config.SpeedLimiter.DefaultKmh
end

local function isIgnoredClass(veh)
    return Config.Compatibility.IgnoreClasses[GetVehicleClass(veh)] == true
end

local function getVehicleBaseSteerLock(veh)
    local model = GetEntityModel(veh)
    if state.baseSteerLockByModel[model] then
        return state.baseSteerLockByModel[model]
    end

    local value = GetVehicleHandlingFloat(veh, 'CHandlingData', 'fSteeringLock')
    state.baseSteerLockByModel[model] = value
    return value
end

local function safeNetId(veh)
    if veh == 0 or not DoesEntityExist(veh) then return nil end
    return VehToNet(veh)
end

local function setPowerModifier(veh, key, value)
    local netId = safeNetId(veh)
    if not netId then return end
    state.powerMods[netId] = state.powerMods[netId] or {}
    state.powerMods[netId][key] = value
end

local function applyPowerStack(veh)
    local netId = safeNetId(veh)
    if not netId then return 1.0 end
    local pack = state.powerMods[netId]
    if not pack then
        SetVehicleCheatPowerIncrease(veh, 1.0)
        return 1.0
    end

    local final = 1.0
    for _, mult in pairs(pack) do
        final = final * mult
    end

    final = clamp(final, Config.PowerStack.Min, Config.PowerStack.Max)
    SetVehicleCheatPowerIncrease(veh, final)
    return final
end

local function clearVehicleState(veh)
    if veh == 0 or not DoesEntityExist(veh) then return end
    SetVehicleCheatPowerIncrease(veh, 1.0)
    SetVehicleSteeringScale(veh, 1.0)
    SetVehicleReduceGrip(veh, false)

    local baseSteerLock = getVehicleBaseSteerLock(veh)
    SetVehicleHandlingFloat(veh, 'CHandlingData', 'fSteeringLock', baseSteerLock)

    local netId = safeNetId(veh)
    if netId then
        state.powerMods[netId] = nil
    end
end

local function getImpactType(veh)
    local fwd = GetEntityForwardVector(veh)
    local vel = GetEntityVelocity(veh)
    local speed = #(vel)

    if speed <= 0.1 then
        return 'unknown'
    end

    local normVel = vel / speed
    local dot = fwd.x * normVel.x + fwd.y * normVel.y + fwd.z * normVel.z

    if dot > 0.45 then
        return 'frontal'
    elseif dot < -0.45 then
        return 'traseira'
    else
        return 'lateral'
    end
end

local function countGroundWheels(veh)
    local total = GetVehicleNumberOfWheels(veh)
    local grounded = 0

    for i = 0, total - 1 do
        if IsVehicleTyreOnPavement(veh, i) or IsVehicleWheelOnGround(veh, i) then
            grounded = grounded + 1
        end
    end

    return grounded, total
end

local function getRolloverAngleDeg(veh)
    local rot = GetEntityRotation(veh, 2)
    return math.max(math.abs(rot.x), math.abs(rot.y))
end

local function disableAirControls()
    local keys = Config.AirControl.DisableInputs
    DisableControlAction(0, keys.SteeringLeft, true)
    DisableControlAction(0, keys.SteeringRight, true)
    DisableControlAction(0, keys.Accelerate, true)
    DisableControlAction(0, keys.Brake, true)
    DisableControlAction(0, keys.Handbrake, true)
end

local function getFallHeight(veh)
    local coords = GetEntityCoords(veh)
    local ray = StartShapeTestRay(coords.x, coords.y, coords.z, coords.x, coords.y, coords.z - 25.0, 1, veh, 7)
    local _, hit, endCoords = GetShapeTestResult(ray)
    if hit == 1 then
        return coords.z - endCoords.z
    end
    return 0.0
end

local function queueExplosion(veh, delaySec)
    local netId = safeNetId(veh)
    if not netId then return end
    if state.queuedExplosion[netId] then return end

    state.queuedExplosion[netId] = true
    CreateThread(function()
        Wait(math.floor(delaySec * 1000))
        if not NetworkDoesEntityExistWithNetworkId(netId) then return end

        local ent = NetToVeh(netId)
        if ent == 0 or not DoesEntityExist(ent) then return end

        local coords = GetEntityCoords(ent)
        AddExplosion(coords.x, coords.y, coords.z, Config.FireExplosion.ExplosionType, Config.FireExplosion.ExplosionDamageScale, true, false, 1.0)
        SetVehicleEngineHealth(ent, -4000.0)
        SetEntityHealth(ent, 0)

        state.queuedExplosion[netId] = nil
        state.fireStage[netId] = nil
    end)
end

local function stageVehicleFire(veh)
    local netId = safeNetId(veh)
    if not netId then return end
    if state.fireStage[netId] then return end
    state.fireStage[netId] = true

    CreateThread(function()
        if veh == 0 or not DoesEntityExist(veh) then return end

        SetVehicleEngineHealth(veh, -200.0)
        SetVehicleEngineOn(veh, false, true, true)
        Wait(Config.FireExplosion.StageDelayMs.Smoke)

        if veh == 0 or not DoesEntityExist(veh) then return end
        StartVehicleFire(veh)
        if Config.FireExplosion.DisableVehicleAfterFireStart then
            SetVehicleUndriveable(veh, true)
        end
        Wait(Config.FireExplosion.StageDelayMs.LightFire)

        if veh == 0 or not DoesEntityExist(veh) then return end
        SetVehicleEngineHealth(veh, -600.0)
        Wait(Config.FireExplosion.StageDelayMs.HeavyFire)

        if veh == 0 or not DoesEntityExist(veh) then return end
        SetVehicleEngineHealth(veh, -1000.0)
    end)
end

local function maybeStartFireAndExplosion(veh, impactKmh, fallHeight)
    if not Config.FireExplosion.Enabled then return end

    local eng = GetVehicleEngineHealth(veh)
    if eng > Config.FireExplosion.CriticalEngineHealth then return end

    local impactFactor = clamp(impactKmh / Config.Damage.ExtremeImpactKmh, 0.0, 1.0)
    local fallFactor = clamp(fallHeight / Config.Tyres.HighFallMeters, 0.0, 1.0)
    local engineFactor = clamp((1000.0 - eng) / 1000.0, 0.0, 1.0)

    local chance = Config.FireExplosion.BaseFireChance
        + (impactFactor * Config.FireExplosion.ImpactWeight)
        + (fallFactor * Config.FireExplosion.FallWeight)
        + (engineFactor * Config.FireExplosion.EngineWeight)

    chance = clamp(chance, 0.0, 0.95)

    if math.random() <= chance then
        stageVehicleFire(veh)
        local delay = randBetween(Config.FireExplosion.ExplosionDelaySec.min, Config.FireExplosion.ExplosionDelaySec.max)
        queueExplosion(veh, delay)
    end
end

local function shakeCamByImpact(impactKmh)
    if not Config.Damage.CameraShake.Enabled then return end

    if impactKmh >= Config.Damage.CameraShake.BigImpactKmh then
        ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', Config.Damage.CameraShake.BigIntensity)
    elseif impactKmh >= Config.Damage.CameraShake.SmallImpactKmh then
        ShakeGameplayCam('SMALL_EXPLOSION_SHAKE', Config.Damage.CameraShake.SmallIntensity)
    end
end

local function chooseRandomTyres(total, count)
    local pool, picked = {}, {}
    for i = 0, total - 1 do pool[#pool + 1] = i end

    for _ = 1, math.min(count, #pool) do
        local idx = math.random(1, #pool)
        picked[#picked + 1] = pool[idx]
        table.remove(pool, idx)
    end

    return picked
end

local function scheduleProgressiveTyreBurst(veh, tyreIndex)
    local netId = safeNetId(veh)
    if not netId then return end
    state.tyreProgressive[netId] = state.tyreProgressive[netId] or {}
    if state.tyreProgressive[netId][tyreIndex] then return end

    state.tyreProgressive[netId][tyreIndex] = true
    CreateThread(function()
        local delay = randBetween(Config.Tyres.ProgressiveBurstDelaySec.min, Config.Tyres.ProgressiveBurstDelaySec.max)
        Wait(math.floor(delay * 1000))

        if NetworkDoesEntityExistWithNetworkId(netId) then
            local ent = NetToVeh(netId)
            if ent ~= 0 and DoesEntityExist(ent) and not IsVehicleTyreBurst(ent, tyreIndex, true) then
                SetVehicleTyreBurst(ent, tyreIndex, true, 1000.0)
            end
        end
    end)
end

local function handleTyreDamageByFall(veh, fallHeight)
    if not Config.Tyres.Enabled then return end
    if fallHeight < Config.Tyres.MediumFallMeters then return end

    local totalTyres = GetVehicleNumberOfWheels(veh)
    if totalTyres <= 0 then return end

    local minDam, maxDam
    if fallHeight >= Config.Tyres.HighFallMeters then
        minDam = Config.Tyres.HighFallDamageTyres.min
        maxDam = Config.Tyres.HighFallDamageTyres.max
    else
        minDam = Config.Tyres.MediumFallDamageTyres.min
        maxDam = Config.Tyres.MediumFallDamageTyres.max
    end

    local count = math.random(minDam, maxDam)
    local tyres = chooseRandomTyres(totalTyres, count)

    for _, tyreIndex in ipairs(tyres) do
        local roll = math.random()
        if roll <= Config.Tyres.BurstChance then
            SetVehicleTyreBurst(veh, tyreIndex, true, 1000.0)
        elseif roll <= (Config.Tyres.BurstChance + Config.Tyres.PunctureChance) then
            SetVehicleTyreBurst(veh, tyreIndex, false, 250.0)
            scheduleProgressiveTyreBurst(veh, tyreIndex)
        end
    end
end

local function applyBurstTyrePull(veh, speedKmh)
    if not Config.Tyres.Enabled or speedKmh < 30.0 then return end

    local totalTyres = GetVehicleNumberOfWheels(veh)
    local leftTyres = { [0] = true, [2] = true, [4] = true, [6] = true }
    local leftBurst, rightBurst = 0, 0
    for i = 0, totalTyres - 1 do
        if IsVehicleTyreBurst(veh, i, false) then
            if leftTyres[i] then
                leftBurst = leftBurst + 1
            else
                rightBurst = rightBurst + 1
            end
        end
    end

    local delta = (leftBurst - rightBurst)
    if delta == 0 then return end

    local rightVec = GetEntityRightVector(veh)
    local force = rightVec * (Config.Tyres.PullForceOnBurst * delta)
    ApplyForceToEntityCenterOfMass(veh, 1, force.x, force.y, 0.0, true, true, true, true)
end

local function applyDamageFromImpact(veh, impactKmh)
    if not Config.Damage.Enabled then return end
    if impactKmh < Config.Damage.CollisionSpeedThresholdKmh then return end

    local kind = getImpactType(veh)
    local typeMult = Config.Damage.TypeMultiplier[kind] or Config.Damage.TypeMultiplier.unknown

    local scaled = impactKmh * Config.Damage.BaseDamageMultiplier * typeMult
    local engineLoss = scaled * 1.35
    local bodyLoss = scaled * 0.85

    SetVehicleEngineHealth(veh, GetVehicleEngineHealth(veh) - engineLoss)
    SetVehicleBodyHealth(veh, GetVehicleBodyHealth(veh) - bodyLoss)

    if impactKmh >= Config.Damage.ExtremeImpactKmh then
        SetVehiclePetrolTankHealth(veh, GetVehiclePetrolTankHealth(veh) - (scaled * 0.75))
    end

    if Config.Damage.PedDamage.Enabled and impactKmh >= Config.Damage.PedDamage.ImpactThresholdKmh then
        local pedDamage = math.floor(clamp(impactKmh * Config.Damage.PedDamage.Multiplier, 0.0, Config.Damage.PedDamage.MaxDamage))
        if pedDamage > 0 then
            ApplyDamageToPed(PlayerPedId(), pedDamage, false)
        end
    end

    shakeCamByImpact(impactKmh)
end

local function computeSpeedLimiterMult(veh, speedKmh)
    if not Config.SpeedLimiter.Enabled then return 1.0 end

    local maxKmh = getVehicleMaxKmh(veh)
    local start = maxKmh * Config.SpeedLimiter.SoftCapStartPercent

    if speedKmh <= start then
        return 1.0
    end

    local alpha = clamp((speedKmh - start) / (maxKmh - start), 0.0, 1.0)
    local mult = 1.0 - (alpha * (1.0 - Config.SpeedLimiter.TorqueReductionMin))

    if speedKmh > maxKmh * 1.04 then
        local vel = GetEntityVelocity(veh)
        SetEntityVelocity(veh, vel.x * 0.995, vel.y * 0.995, vel.z)
    end

    return mult
end

local function applyHighSpeedInstability(veh, speedKmh)
    if not Config.HighSpeedInstability.Enabled then
        SetVehicleSteeringScale(veh, 1.0)
        SetVehicleHandlingFloat(veh, 'CHandlingData', 'fSteeringLock', getVehicleBaseSteerLock(veh))
        return
    end

    local maxKmh = getVehicleMaxKmh(veh)
    local start = maxKmh * Config.HighSpeedInstability.StartPercent

    if speedKmh < start then
        SetVehicleSteeringScale(veh, 1.0)
        SetVehicleHandlingFloat(veh, 'CHandlingData', 'fSteeringLock', getVehicleBaseSteerLock(veh))
        return
    end

    local alpha = clamp((speedKmh - start) / (maxKmh - start), 0.0, 1.0)
    local steerLoss = alpha * Config.HighSpeedInstability.MaxSteerAssistLoss
    SetVehicleSteeringScale(veh, 1.0 + steerLoss)

    local baseSteerLock = getVehicleBaseSteerLock(veh)
    local lockMult = 1.0 - (alpha * Config.HighSpeedInstability.SteeringLockReduction)
    SetVehicleHandlingFloat(veh, 'CHandlingData', 'fSteeringLock', baseSteerLock * lockMult)

    local now = GetGameTimer()
    if (now - state.lastInstabilityTick) >= Config.HighSpeedInstability.JitterIntervalMs then
        state.lastInstabilityTick = now
        local rightVec = GetEntityRightVector(veh)
        local jitter = (math.random() * 2.0 - 1.0) * Config.HighSpeedInstability.DriftForce * alpha
        ApplyForceToEntityCenterOfMass(veh, 1, rightVec.x * jitter, rightVec.y * jitter, 0.0, true, true, true, true)
    end

    local steer = GetControlNormal(0, 59)
    SetControlNormal(0, 59, steer * (1.0 - (alpha * 0.35)))
end

local function applyAirControlRules(veh)
    if not Config.AirControl.Enabled then
        SetVehicleReduceGrip(veh, false)
        return 0.0, 0, 0, 0.0
    end

    local grounded, total = countGroundWheels(veh)
    local fallHeight = getFallHeight(veh)
    local rollover = getRolloverAngleDeg(veh)

    local airborne = grounded == 0 and total > 0
    local isHardAir = airborne and fallHeight > Config.AirControl.HardDisableHeightMeters
    local isSoftAir = airborne and fallHeight > Config.AirControl.SoftHeightMeters
    local isRollover = Config.AirControl.DisableOnRollover and rollover >= Config.AirControl.RolloverAngleThreshold

    if Config.AirControl.ReduceGripInAir then
        if Config.AirControl.ProgressiveGripLoss then
            local gripLoss = clamp(fallHeight / Config.AirControl.HardDisableHeightMeters, 0.0, 1.0)
            SetVehicleReduceGrip(veh, airborne and gripLoss > Config.AirControl.GripLossStart)
        else
            SetVehicleReduceGrip(veh, airborne)
        end
    end

    if isHardAir or isRollover or (isSoftAir and grounded < Config.AirControl.MinGroundWheelsForPartial) then
        disableAirControls()
    end

    if airborne and not state.airborneSince then
        state.airborneSince = GetGameTimer()
    elseif (not airborne) and state.airborneSince then
        state.airborneSince = nil
    end

    return fallHeight, grounded, total, rollover
end

local function processCollision(veh, speedKmh, fallHeight)
    local curBody = GetVehicleBodyHealth(veh)
    local curEngine = GetVehicleEngineHealth(veh)

    local bodyDrop = state.lastBodyHealth - curBody
    local engineDrop = state.lastEngineHealth - curEngine

    local curVelocity = GetEntityVelocity(veh)
    local velDiff = state.lastVelocity - curVelocity
    local vectorImpact = #(velDiff) * 3.6 * Config.Damage.VectorImpactWeight

    local decelImpact = math.max(0.0, state.lastSpeed - speedKmh)
    local estimatedImpact = math.max(vectorImpact, decelImpact, (bodyDrop * 0.15), (engineDrop * 0.12))

    if estimatedImpact >= Config.Damage.CollisionSpeedThresholdKmh then
        applyDamageFromImpact(veh, estimatedImpact)
        maybeStartFireAndExplosion(veh, estimatedImpact, fallHeight)
        handleTyreDamageByFall(veh, fallHeight)
    end

    state.lastBodyHealth = curBody
    state.lastEngineHealth = curEngine
    state.lastVelocity = curVelocity
end

local function cleanupStaleVehicleState()
    for netId in pairs(state.powerMods) do
        if not NetworkDoesEntityExistWithNetworkId(netId) then
            state.powerMods[netId] = nil
            state.queuedExplosion[netId] = nil
            state.fireStage[netId] = nil
            state.tyreProgressive[netId] = nil
        end
    end
end

local function hasDriveControl(veh, ped)
    return GetPedInVehicleSeat(veh, -1) == ped
end

CreateThread(function()
    math.randomseed(GetGameTimer())

    while true do
        Wait(Config.TickRate.Core)

        local ped = PlayerPedId()
        cleanupStaleVehicleState()
        if not IsPedInAnyVehicle(ped, false) then
            if state.inVehicle and state.veh ~= 0 then
                clearVehicleState(state.veh)
            end
            state.inVehicle = false
            state.veh = 0
            goto continue
        end

        local veh = GetVehiclePedIsIn(ped, false)
        if veh == 0 or not DoesEntityExist(veh) or isIgnoredClass(veh) then
            goto continue
        end

        state.inVehicle = true
        state.veh = veh
        state.ped = ped

        if not hasDriveControl(veh, ped) then
            goto continue
        end

        local speedKmh = toKmh(GetEntitySpeed(veh))

        local fallHeight, grounded, total, rollover = applyAirControlRules(veh)

        setPowerModifier(veh, 'speedLimiter', computeSpeedLimiterMult(veh, speedKmh))

        applyHighSpeedInstability(veh, speedKmh)
        applyBurstTyrePull(veh, speedKmh)
        processCollision(veh, speedKmh, fallHeight)

        local appliedPower = applyPowerStack(veh)
        state.lastSpeed = speedKmh

        if Config.Debug then
            local eng = GetVehicleEngineHealth(veh)
            local body = GetVehicleBodyHealth(veh)
            local msg = ('~b~QBX Physics~w~\nVel: %.1f km/h\nAlt: %.2f m\nWheels: %d/%d\nRoll: %.1f\nEngine: %.1f\nBody: %.1f\nPower: %.2f')
                :format(speedKmh, fallHeight or 0.0, grounded or 0, total or 0, rollover or 0.0, eng, body, appliedPower)
            drawDebug(msg)
        end

        ::continue::
    end
end)

CreateThread(function()
    while true do
        Wait(Config.TickRate.Slipstream)
        if not Config.Slipstream.Enabled then goto continue end

        local ped = PlayerPedId()
        if not IsPedInAnyVehicle(ped, false) then goto continue end

        local myVeh = GetVehiclePedIsIn(ped, false)
        if myVeh == 0 or not DoesEntityExist(myVeh) then goto continue end
        if not hasDriveControl(myVeh, ped) then goto continue end
        if isIgnoredClass(myVeh) then goto continue end

        local mySpeed = toKmh(GetEntitySpeed(myVeh))
        if mySpeed < Config.Slipstream.MinSpeedKmh then
            setPowerModifier(myVeh, 'slipstreamRear', 1.0)
            goto continue
        end

        local myCoords = GetEntityCoords(myVeh)
        local myForward = GetEntityForwardVector(myVeh)
        local vehicles = GetGamePool('CVehicle')
        local scanRadius = Config.Slipstream.PoolScanRadius

        local bestVeh, bestDist = 0, Config.Slipstream.MaxDistance + 0.01

        for _, veh in ipairs(vehicles) do
            if veh ~= myVeh and DoesEntityExist(veh) and not IsEntityDead(veh) then
                local coords = GetEntityCoords(veh)
                local dist = #(coords - myCoords)

                if dist <= scanRadius and dist < bestDist and dist <= Config.Slipstream.MaxDistance then
                    local toTarget = (coords - myCoords)
                    local len = #toTarget
                    if len > 0.001 then
                        local dir = toTarget / len
                        local dot = myForward.x * dir.x + myForward.y * dir.y + myForward.z * dir.z
                        if dot > 0.2 then
                            local targetForward = GetEntityForwardVector(veh)
                            local alignDot = myForward.x * targetForward.x + myForward.y * targetForward.y + myForward.z * targetForward.z
                            local angle = math.deg(math.acos(clamp(alignDot, -1.0, 1.0)))
                            if angle <= Config.Slipstream.MaxAngleDiffDeg then
                                bestVeh, bestDist = veh, dist
                            end
                        end
                    end
                end
            end
        end

        setPowerModifier(myVeh, 'slipstreamRear', 1.0)

        if state.lastFrontVeh ~= 0 and state.lastFrontVeh ~= bestVeh and DoesEntityExist(state.lastFrontVeh) then
            setPowerModifier(state.lastFrontVeh, 'slipstreamFront', 1.0)
            applyPowerStack(state.lastFrontVeh)
        end

        if bestVeh ~= 0 then
            local alpha = clamp(1.0 - (bestDist / Config.Slipstream.MaxDistance), 0.0, 1.0)
            local rearBoost = 1.0 + ((Config.Slipstream.RearBoostMax - 1.0) * alpha)
            local frontDrag = 1.0 - ((1.0 - Config.Slipstream.FrontDragMin) * alpha)

            setPowerModifier(myVeh, 'slipstreamRear', rearBoost)
            setPowerModifier(bestVeh, 'slipstreamFront', frontDrag)

            local pull = myForward * (Config.Slipstream.SuctionForce * alpha)
            ApplyForceToEntityCenterOfMass(myVeh, 1, pull.x, pull.y, 0.0, true, true, true, true)
            local side = GetEntityRightVector(myVeh)
            local turbulence = (math.random() - 0.5) * Config.Slipstream.TurbulenceForce * alpha
            ApplyForceToEntityCenterOfMass(myVeh, 1, side.x * turbulence, side.y * turbulence, 0.0, true, true, true, true)

            applyPowerStack(bestVeh)
            state.lastFrontVeh = bestVeh
        else
            state.lastFrontVeh = 0
        end

        applyPowerStack(myVeh)

        ::continue::
    end
end)
