-- Script controls the automated greenhouse with arm
-- Arm is controlled by type of seed and 3-position controller
local LT = ic.enums.LogicType
local ST = ic.enums.LogicSlotType
local PLANT_COUNT = 50
local OUTPUT_ADDRESS = 51
local INPUT_ADDRESS = 52

local SortingClass = {
    Default = 0,
    Kits = 1,
    Tools = 2,
    Resources = 3,
    Food = 4,
    Clothing = 5,
    Appliances = 6,
    Atmospherics = 7,
    Storage = 8,
    Ores = 9,
    Ices = 10,
}

local Class = {
    None = 0,
    Helmet = 1,
    Suit = 2,
    Back = 3,
    GasFilter = 4,
    GasCanister = 5,
    Motherboard = 6,
    Circuitboard = 7,
    DataDisk = 8,
    Organ = 9,
    Ore = 10,
    Plant = 11,
    Uniform = 12,
    Entity = 13,
    Battery = 14,
    Egg = 15,
    Belt = 16,
    Tool = 17,
    Appliance = 18,
    Ingot = 19,
    Torpedo = 20,
    Cartridge = 21,
    AccessCard = 22,
    Magazine = 23,
    Circuit = 24,
    Bottle = 25,
    ProgrammableChip = 26,
    Glasses = 27,
    CreditCard = 28,
    DirtCanister = 29,
    SensorProcessingUnit = 30,
    LiquidCanister = 31,
    LiquidBottle = 32,
    Wreckage = 33,
    SoundCartridge = 34,
    DrillHead = 35,
    ScanningHead = 36,
    Flare = 37,
    Blocked = 38,
    SuitMod = 39,
    Crate = 40,
    Portables = 41,
    RocketPayload = 42,
    AutoInjector = 43,
}

local Color = {
    Blue = 0,
    Gray = 1,
    Green = 2,
    Orange = 3,
}

local ConsoleState = {
    Idle = 0,
    Proceed = 1,
    Clear = 2,
    Off = 3,
}

local PlantState = {
    Empty = 0,
    Growing = 1,
    Seeding = 2,
    Mature = 3,
    Dead = 10
}

local Console = {}
Console.__index = Console

function Console:init()
    self.state = ConsoleState.Off
    for _, switch in ipairs({ self.sw_on, self.sw_proceed, self.sw_clear }) do
        ic.write_id(switch, LT.On, 0)
        ic.write_id(switch, LT.Color, Color.Gray)
    end
end

function Console:proceed()
    local on = ic.read_id(self.sw_on, LT.On) == 1
    local newState = ConsoleState.Off

    if on then
        local proceed_state = ic.read_id(self.sw_proceed, LT.On) == 1
        local clear_state = ic.read_id(self.sw_clear, LT.On) == 1

        if self.state == ConsoleState.Proceed then
            newState = clear_state and ConsoleState.Clear or proceed_state and ConsoleState.Proceed or ConsoleState.Idle
        else
            newState = proceed_state and ConsoleState.Proceed or clear_state and ConsoleState.Clear or ConsoleState.Idle
        end

        if proceed_state and newState ~= ConsoleState.Proceed then
            ic.write_id(self.sw_proceed, LT.On, 0)
        end
        if clear_state and newState ~= ConsoleState.Clear then
            ic.write_id(self.sw_clear, LT.On, 0)
        end
    elseif self.state ~= ConsoleState.Off then
        ic.write_id(self.sw_proceed, LT.On, 0)
        ic.write_id(self.sw_clear, LT.On, 0)
    end

    if newState ~= self.state then
        ic.write_id(self.sw_on, LT.Color, on and Color.Green or Color.Gray)
        ic.write_id(self.sw_proceed, LT.Color, newState == ConsoleState.Proceed and Color.Blue or Color.Gray)
        ic.write_id(self.sw_clear, LT.Color, newState == ConsoleState.Clear and Color.Orange or Color.Gray)
        self.state = newState
    end
end

local Device = {}
Device.__index = Device

function Device.new()
    local self = setmetatable({
        seed_store = ic.find("gh3-seed-store"),
        seed_ref = ic.find("gh3-seed-ref"),
        arm = ic.find("gh3-arm"),
        gh_input = ic.find("gh3-input"),
        gh_output = ic.find("gh3-output"),
        gh_sorter = ic.find("gh3-sorter"),
        console = setmetatable({
            sw_on = ic.find("gh3-console-sw-on"),
            sw_proceed = ic.find("gh3-console-sw-proceed"),
            sw_clear = ic.find("gh3-console-sw-clear"),  
            sw_to_store = ic.find("gh3-console-sw-to-store")
        }, Console),
        plants = {},
        plants_stat = {}
    }, Device)

    self.console:init()
    ic.write_id(self.gh_output, LT.On, 0)

    -- Digital flip-flop splitter, fixed route until Mode changes.
    ic.write_id(self.gh_sorter, LT.Setting, 0)
    ic.write_id(self.gh_sorter, LT.SettingOutput, 0)
    ic.write_id(self.gh_sorter, LT.Mode, 0)

    for index = 1, PLANT_COUNT do
        self.plants[index] = {
            station = index,
            id = ic.find("gh3-plant-" .. index),
            state = PlantState.Empty,
        }
    end

    return self
end

function Device:proceedSorter()
    
    if ic.read_id(self.gh_output, LT.Open) ~= 1 then
        return
    end

    if ic.read_slot_id(self.gh_output, 0, ST.Occupied) ~= 1 then
        return
    end

    local class = ic.read_slot_id(self.gh_output, 0, ST.Class)
    local sorting_class = ic.read_slot_id(self.gh_output, 0, ST.SortingClass)
    local is_harvest = class == Class.Plant and sorting_class == SortingClass.Resources -- For seeds it is Food 
    local to_refinery = is_harvest and ic.read_id(self.console.sw_to_store, LT.On) == 0

    -- Seeds and all other items go to local storage.
    ic.write_id(self.gh_sorter, LT.Mode, to_refinery and 1 or 0) -- 1 - down, 0 - local store
    ic.write_id(self.gh_output, LT.On, 1)
    ic.write_id(self.gh_output, LT.Open, 0)
end

function Device:getPlantState(id)
    if ic.read_slot_id(id, 0, ST.Occupied) ~= 1 then
        return PlantState.Empty
    end

    if ic.read_slot_id(id, 0, ST.Health) == 0 then
        return PlantState.Dead
    end

    local seeding = ic.read_slot_id(id, 0, ST.Seeding)
    if seeding == 1 then
        return PlantState.Seeding
    end

    -- Wait for the seeding stage before harvesting.
    if seeding == -1 then
        return PlantState.Growing
    end

    if ic.read_slot_id(id, 0, ST.Mature) == 1 then
        return PlantState.Mature
    end

    return PlantState.Growing
end

function Device:collectPlantsData()
    local stats = self.plants_stat

    for _, state in pairs(PlantState) do
        stats[state] = 0
    end

    for _, plant in ipairs(self.plants) do
        plant.state = self:getPlantState(plant.id)
        stats[plant.state] = stats[plant.state] + 1
    end
end

local device = Device.new()

function tick(dt)
    device.console:proceed()
    device:proceedSorter()
    device:collectPlantsData()
end
