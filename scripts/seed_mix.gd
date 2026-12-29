class_name SeedMix
extends RefCounted
## Fixed seed derivation, independent of Godot's hash(), which is not promised to stay the same
## across engine versions.
##
## All arithmetic is modulo 2^64. GDScript integers are signed 64-bit and wrap on overflow, which
## gives the same bit pattern as unsigned 64-bit arithmetic. GDScript's >> copies the sign bit,
## so _shift() clears it to make a logical shift. Constants above 2^63 - 1 are built from 32-bit
## halves because GDScript cannot parse a hexadecimal literal that large.


## Builds a 64-bit value from its high and low 32 bits.
static func _bits(high: int, low: int) -> int:
	return (high << 32) | low


static func _shift(value: int, count: int) -> int:
	return ((value >> 1) & 0x7FFFFFFFFFFFFFFF) >> (count - 1)


static func _finalize(value: int) -> int:
	var z := value
	z = (z ^ _shift(z, 30)) * _bits(0xBF58476D, 0x1CE4E5B9)
	z = (z ^ _shift(z, 27)) * _bits(0x94D049BB, 0x133111EB)
	return z ^ _shift(z, 31)


## SplitMix64: finalizes base_seed + (index + 1) * 0x9E3779B97F4A7C15, modulo 2^64.
static func for_index(base_seed: int, index: int) -> int:
	var golden := _bits(0x9E3779B9, 0x7F4A7C15)
	return _finalize(base_seed + (index + 1) * golden)


## Finalizes base_seed plus the FNV-1a 64-bit hash of text's UTF-8 bytes, modulo 2^64.
static func for_name(base_seed: int, text: String) -> int:
	var h := _bits(0xCBF29CE4, 0x84222325)
	var prime := 0x100000001B3
	for byte: int in text.to_utf8_buffer():
		h = (h ^ byte) * prime
	return _finalize(base_seed + h)
