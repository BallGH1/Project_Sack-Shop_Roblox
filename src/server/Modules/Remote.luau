-- Remote: ขอ RemoteEvent/RemoteFunction ตามชื่อ (ปกติ Rojo สร้างไว้ใน default.project.json แล้ว ไม่มีก็สร้างให้)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

return function(className: string, name: string): any
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local remote = remotes:FindFirstChild(name)
	if not remote then
		remote = Instance.new(className)
		remote.Name = name
		remote.Parent = remotes
	end
	return remote
end
