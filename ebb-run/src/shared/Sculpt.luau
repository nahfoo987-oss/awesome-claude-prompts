--!strict
-- Unpacks the sculpted creatures made by art/sculpt.py into plain vertex lists.
local Sculpt = {}

export type Piece = { name: string, verts: number, faces: number, low: { number }, high: { number }, pivot: { number }, data: string }
export type Mesh = {
	-- positions are measured from `middle`, the centre of the piece's own box
	positions: { { number } }, normals: { { number } }, colours: { { number } }, faces: { { number } }, middle: { number },
}

local VALUE: { [number]: number } = {}
for i = 1, 64 do
	VALUE[string.byte("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/", i)] = i - 1
end

function Sculpt.bytes(text: string): buffer
	local length = #text
	local out = buffer.create(length // 4 * 3)
	local at = 0
	for i = 1, length, 4 do
		local a, b, c, d = string.byte(text, i, i + 3)
		local n = VALUE[a] * 262144 + VALUE[b] * 4096 + (VALUE[c] or 0) * 64 + (VALUE[d] or 0)
		buffer.writeu8(out, at, n // 65536)
		buffer.writeu8(out, at + 1, n // 256 % 256)
		buffer.writeu8(out, at + 2, n % 256)
		at += 3
	end
	return out
end

function Sculpt.unpack(piece: Piece): Mesh
	local raw = Sculpt.bytes(piece.data)
	local n, low, high = piece.verts, piece.low, piece.high
	local positions: { { number } }, normals: { { number } } = {}, {}
	local colours: { { number } }, faces: { { number } } = {}, {}
	for v = 0, n - 1 do
		local p, q, c = {}, {}, {}
		for k = 0, 2 do
			p[k + 1] = (buffer.readu16(raw, v * 6 + k * 2) / 65535 - 0.5) * (high[k + 1] - low[k + 1])
			q[k + 1] = buffer.readi8(raw, n * 6 + v * 3 + k) / 127
			c[k + 1] = buffer.readu8(raw, n * 9 + v * 3 + k) / 255
		end
		positions[v + 1], normals[v + 1], colours[v + 1] = p, q, c
	end
	for f = 0, piece.faces - 1 do
		local start = n * 12 + f * 6
		faces[f + 1] = { buffer.readu16(raw, start) + 1, buffer.readu16(raw, start + 2) + 1, buffer.readu16(raw, start + 4) + 1 }
	end
	local middle = { (low[1] + high[1]) / 2, (low[2] + high[2]) / 2, (low[3] + high[3]) / 2 }
	return { positions = positions, normals = normals, colours = colours, faces = faces, middle = middle }
end

return Sculpt
