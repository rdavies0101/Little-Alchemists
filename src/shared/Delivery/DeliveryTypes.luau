--!strict
-- Types for town deliveries and VIPs, shared by server and client.

-- One effect line of an order: how many doses, how many handed in so far.
export type OrderLine = { effect: string, count: number, delivered: number }

export type Order = {
	id: number,
	landmarkId: string,
	landmarkName: string,
	person: string, -- who ordered it (named, so players learn the town)
	area: string, -- the district it is in ("" when the map has none)
	lines: { OrderLine },
	day: number, -- in-game day it was posted (taken orders never expire)
	paid: number, -- gold paid for it so far (completion bonus is based on this)
}

export type LandmarkView = { id: string, name: string, area: string, position: Vector3 }

export type VipView = {
	id: number,
	effect: string,
	minQuality: number,
	position: Vector3,
	landmarkName: string,
	leavesAt: number, -- server time (Workspace:GetServerTimeNow())
	served: boolean,
}

-- Server -> owning client.
export type DeliveryView = {
	offers: { Order }, -- the orders on the board last opened
	boardName: string,
	open: boolean, -- true when the player just opened a board
	active: { Order },
	maxActive: number,
	landmarks: { LandmarkView },
	tripStops: number, -- landmarks served on the current trip
	vip: VipView?,
}

return nil
