--!strict
-- Uploaded images for the delivery request card and the town map notice board.
local function image(id: number): string
	return `rbxassetid://{id}`
end

return {
	Panel_Background = image(125251659444426),
	Header_DeliveryRequest = image(108473249085086),
	Button_Close = image(117192093491649),
	Button_Primary_Blank = image(89947203394008),
	Location_Plate_Blank = image(81862012698183),
	Potion_Slot_Empty = image(122276691640587),
	Rewards_Strip_Blank = image(73727732015991),
	Reward_Chip_Blank = image(138599710860946),
	Rewards_Label_Blank = image(125288356001644),
	Icon_Gold = image(132974279062583),
	Icon_XP = image(107615521925116),
	Icon_Location = image(121005036126771),
	Blank_Nameplate = image(138505060136748),
	Delivery_Marker = image(133638077380191),
	Delivery_Alert_Marker = image(126734880199047),
} :: { [string]: string }
