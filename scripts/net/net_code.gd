extends RefCounted
## Join codes: IPv4 address and UDP port (6 bytes) as 10 Crockford base32
## characters, shown as XXXXX-XXXXX. Decoding also accepts "a.b.c.d[:port]".

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const DEFAULT_PORT := 7777


static func encode(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4 or port <= 0 or port > 65535:
		return ""
	var value := 0
	for part in parts:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return ""
		value = value * 256 + int(part)
	value = value * 65536 + port
	var text := ""
	for i in 10:
		text = ALPHABET[value & 31] + text
		value >>= 5
	return text.substr(0,5) + "-" + text.substr(5)


## Returns [ip, port] or [] when the text is neither a code nor an address.
static func decode(text: String) -> Array:
	var raw := text.strip_edges()
	if raw.count(".") == 3:
		var host := raw
		var port := DEFAULT_PORT
		if ":" in raw:
			host = raw.get_slice(":",0)
			port = int(raw.get_slice(":",1))
		return [host, port] if encode(host, port) != "" else []
	var clean := raw.to_upper().replace("-","").replace(" ","")
	clean = clean.replace("O","0").replace("I","1").replace("L","1")
	if clean.length() != 10:
		return []
	var value := 0
	for c in clean:
		var digit := ALPHABET.find(c)
		if digit < 0:
			return []
		value = value * 32 + digit
	if value >> 48:
		return []
	var port := value & 0xFFFF
	value >>= 16
	var ip := "%d.%d.%d.%d" % [(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255]
	return [ip, port] if port > 0 else []


## Local IPv4 addresses, best first: Radmin VPN, Tailscale, LAN, the rest.
static func addresses() -> Array:
	var found := []
	for address in IP.get_local_addresses():
		if address.count(".") != 3 or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		found.append(address)
	found.sort_custom(func(a, b): return rank(a) < rank(b))
	return found


static func rank(ip: String) -> int:
	var parts := ip.split(".")
	var a := int(parts[0])
	var b := int(parts[1])
	if a == 26:
		return 0                    # Radmin VPN
	if a == 100 and b >= 64 and b < 128:
		return 1                    # Tailscale
	if a == 192 and b == 168 or a == 10 or a == 172 and b >= 16 and b < 32:
		return 2                    # LAN
	return 3


static func label(ip: String) -> String:
	return ["Radmin VPN","Tailscale","LAN","Internet / other"][rank(ip)]
