Config = {}

-- Geral
Config.Debug = false
Config.Locale = 'pt-BR'

-- Performance (ms)
Config.TickRate = {
    Core = 50,
    Slipstream = 250,
    Damage = 100,
    Debug = 250,
}

Config.PowerStack = {
    Min = 0.25,
    Max = 1.15,
}

-- 1) Controle aéreo
Config.AirControl = {
    Enabled = true,
    SoftHeightMeters = 0.5,
    HardDisableHeightMeters = 1.0,
    MinGroundWheelsForPartial = 1,
    DisableOnRollover = true,
    RolloverAngleThreshold = 75.0,
    ReduceGripInAir = true,
    ProgressiveGripLoss = true,
    GripLossStart = 0.30,
    DisableInputs = {
        SteeringLeft = 63,
        SteeringRight = 64,
        Accelerate = 71,
        Brake = 72,
        Handbrake = 76,
    }
}

-- 2) Dano realista
Config.Damage = {
    Enabled = true,
    BaseDamageMultiplier = 1.15,
    CollisionSpeedThresholdKmh = 8.0,
    SevereImpactKmh = 90.0,
    ExtremeImpactKmh = 140.0,
    VectorImpactWeight = 1.0,
    PedDamage = {
        Enabled = true,
        ImpactThresholdKmh = 80.0,
        Multiplier = 0.5,
        MaxDamage = 85,
    },

    TypeMultiplier = {
        frontal = 1.25,
        lateral = 1.0,
        traseira = 0.85,
        unknown = 1.0,
    },

    CameraShake = {
        Enabled = true,
        SmallImpactKmh = 20.0,
        BigImpactKmh = 70.0,
        SmallIntensity = 0.12,
        BigIntensity = 0.28,
    }
}

-- 3) Fogo e explosão
Config.FireExplosion = {
    Enabled = true,
    CriticalEngineHealth = 260.0,
    BaseFireChance = 0.25,
    ImpactWeight = 0.35,
    FallWeight = 0.25,
    EngineWeight = 0.40,
    ExplosionDelaySec = { min = 5, max = 15 },
    ExplosionType = 2,
    ExplosionDamageScale = 1.0,

    StageDelayMs = {
        Smoke = 1000,
        LightFire = 1500,
        HeavyFire = 2000,
    },
    DisableVehicleAfterFireStart = true,
}

-- 5) Pneus
Config.Tyres = {
    Enabled = true,
    MediumFallMeters = 2.5,
    HighFallMeters = 4.5,
    MediumFallDamageTyres = { min = 1, max = 2 },
    HighFallDamageTyres = { min = 2, max = 4 },
    PunctureChance = 0.60,
    BurstChance = 0.40,
    ProgressiveBurstDelaySec = { min = 6, max = 12 },
    PullForceOnBurst = 0.18,
}

-- 6) Limitador por veículo específico (km/h)
Config.SpeedLimiter = {
    Enabled = true,
    -- Fallback caso o modelo não esteja listado
    DefaultKmh = 210.0,

    -- Limitador por modelo específico (spawn name)
    -- Exemplo: ['sultanrs'] = 235.0
    MaxByModelKmh = {
        ['adder'] = 250.0,
        ['zentorno'] = 245.0,
        ['elegy'] = 230.0,
        ['sultanrs'] = 235.0,
        ['buffalo'] = 220.0,
        ['tailgater'] = 205.0,
        ['futo'] = 200.0,
        ['bison'] = 170.0,
        ['rumpo'] = 165.0,
        ['police'] = 240.0,
    },
    SoftCapStartPercent = 0.90,
    TorqueReductionMin = 0.35,
}

-- 7) Instabilidade em alta
Config.HighSpeedInstability = {
    Enabled = true,
    StartPercent = 0.80,
    MaxSteerAssistLoss = 0.18,
    DriftForce = 0.22,
    JitterIntervalMs = 300,
    SteeringLockReduction = 0.20,
}

-- 8) Slipstream global
Config.Slipstream = {
    Enabled = true,
    MinSpeedKmh = 80.0,
    MaxDistance = 10.0,
    MaxAngleDiffDeg = 16.0,
    RearBoostMax = 1.10,
    FrontDragMin = 0.94,
    SuctionForce = 0.35,
    TurbulenceForce = 0.10,
    PoolScanRadius = 60.0,
}

-- 11) Compatibilidade
Config.Compatibility = {
    UseQBXStateBagHints = true,
    RespectVehicleEngineState = true,
    IgnoreClasses = {
        [13] = true,
        [14] = true,
        [15] = true,
        [16] = true,
        [21] = true,
    }
}

-- 12) Debug
Config.DebugUi = {
    DrawText = true,
    Position = { x = 0.015, y = 0.77 },
    Scale = 0.34,
}
