-- Money: เขียนจำนวนเงินให้อ่านง่าย 12345 → ฿12,345
return function(amount: number): string
	local text = tostring(math.floor(amount))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return "฿" .. (formatted:gsub("^,", ""))
end
