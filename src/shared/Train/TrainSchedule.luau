-- TrainSchedule: คำนวณว่าหัวขบวนอยู่ตรงไหนของราง ณ เวลาหนึ่ง (ระยะตามแนวราง หน่วย studs)
-- ใช้เวลาจาก workspace:GetServerTimeNow() ทุกเครื่องจึงเห็นรถตำแหน่งเดียวกันโดยไม่ต้องส่ง remote
-- ฝั่ง server เรียกตัวเดียวกันนี้ได้ ถ้าภายหลังต้องรู้ว่ารถจอดอยู่หรือยัง

export type Phase = "Arriving" | "Stopped" | "Departing" | "Away"

export type Config = {
	CruiseSpeed: number,
	Acceleration: number,
	Braking: number,
	DwellSeconds: number,
	AwaySeconds: number,
}

local TrainSchedule = {}
TrainSchedule.__index = TrainSchedule

-- startS = จุดเริ่ม (ทั้งขบวนยังซ่อนอยู่) / stopS = จุดจอด / endS = จุดที่ทั้งขบวนซ่อนแล้ว
function TrainSchedule.new(config: Config, startS: number, stopS: number, endS: number)
	local speed = config.CruiseSpeed
	local brakeDistance = speed ^ 2 / (2 * config.Braking)
	local accelDistance = speed ^ 2 / (2 * config.Acceleration)
	assert(stopS - startS >= brakeDistance, "TrainSchedule: ระยะก่อนถึงสถานีสั้นกว่าระยะเบรก")
	assert(endS - stopS >= accelDistance, "TrainSchedule: ระยะหลังสถานีสั้นกว่าระยะเร่ง")

	local self = setmetatable({
		Config = config,
		StartS = startS,
		StopS = stopS,
		EndS = endS,
		BrakeDistance = brakeDistance,
		AccelDistance = accelDistance,
		ApproachTime = (stopS - startS - brakeDistance) / speed,
		BrakeTime = speed / config.Braking,
		AccelTime = speed / config.Acceleration,
		LeaveTime = (endS - stopS - accelDistance) / speed,
		Period = 0,
	}, TrainSchedule)
	self.Period = self.ApproachTime + self.BrakeTime + config.DwellSeconds + self.AccelTime + self.LeaveTime + config.AwaySeconds
	return self
end

-- คืน (ตำแหน่งหัวขบวน, ความเร็ว, สถานะ)
function TrainSchedule:Sample(now: number): (number, number, Phase)
	local config: Config = self.Config
	local speed = config.CruiseSpeed
	local t = now % self.Period

	if t < self.ApproachTime then
		return self.StartS + speed * t, speed, "Arriving"
	end
	t -= self.ApproachTime

	if t < self.BrakeTime then
		local base = self.StopS - self.BrakeDistance
		return base + speed * t - config.Braking * t ^ 2 / 2, speed - config.Braking * t, "Arriving"
	end
	t -= self.BrakeTime

	if t < config.DwellSeconds then
		return self.StopS, 0, "Stopped"
	end
	t -= config.DwellSeconds

	if t < self.AccelTime then
		return self.StopS + config.Acceleration * t ^ 2 / 2, config.Acceleration * t, "Departing"
	end
	t -= self.AccelTime

	if t < self.LeaveTime then
		return self.StopS + self.AccelDistance + speed * t, speed, "Departing"
	end

	return self.EndS, 0, "Away"
end

return TrainSchedule
