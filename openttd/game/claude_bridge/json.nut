const JSON_HEX_DIGITS = "0123456789abcdef";

function JsonUnicodeEscape(code_unit) {
	return "\\u"
		+ JSON_HEX_DIGITS[(code_unit >> 12) & 0xF].tochar()
		+ JSON_HEX_DIGITS[(code_unit >> 8) & 0xF].tochar()
		+ JSON_HEX_DIGITS[(code_unit >> 4) & 0xF].tochar()
		+ JSON_HEX_DIGITS[code_unit & 0xF].tochar();
}

function JsonCodePointEscape(code_point) {
	if (code_point < 0x10000) return JsonUnicodeEscape(code_point);
	local offset = code_point - 0x10000;
	return JsonUnicodeEscape(0xD800 + (offset >> 10)) + JsonUnicodeEscape(0xDC00 + (offset & 0x3FF));
}

function JsonUtf8SequenceLength(lead_byte) {
	if (lead_byte >= 0xF0) return 4;
	if (lead_byte >= 0xE0) return 3;
	return 2;
}

/* Output is pure ASCII, so a reply can be cut into chunks at any byte. */
function JsonEscape(text) {
	local escaped = "";
	local length = text.len();
	local index = 0;
	while (index < length) {
		local byte = text[index] & 0xFF;
		if (byte == 0x22 || byte == 0x5C) {
			escaped += "\\" + byte.tochar();
			index++;
			continue;
		}
		if (byte < 0x20) {
			escaped += JsonUnicodeEscape(byte);
			index++;
			continue;
		}
		if (byte < 0x80) {
			escaped += byte.tochar();
			index++;
			continue;
		}
		local sequence_length = JsonUtf8SequenceLength(byte);
		if (index + sequence_length > length) {
			escaped += "?";
			index++;
			continue;
		}
		local code_point = byte & (0xFF >> (sequence_length + 1));
		for (local offset = 1; offset < sequence_length; offset++) {
			code_point = (code_point << 6) | (text[index + offset] & 0x3F);
		}
		escaped += JsonCodePointEscape(code_point);
		index += sequence_length;
	}
	return escaped;
}

function JsonJoin(parts) {
	local joined = "";
	foreach (index, part in parts) {
		joined += (index == 0 ? "" : ",") + part;
	}
	return joined;
}

function JsonEncode(value) {
	local kind = typeof value;
	if (kind == "null") return "null";
	if (kind == "bool") return value ? "true" : "false";
	if (kind == "integer" || kind == "float") return value.tostring();
	if (kind == "string") return "\"" + JsonEscape(value) + "\"";
	if (kind == "array") {
		local items = [];
		foreach (item in value) items.append(JsonEncode(item));
		return "[" + JsonJoin(items) + "]";
	}
	if (kind == "table") {
		local members = [];
		foreach (key, member in value) members.append("\"" + JsonEscape(key.tostring()) + "\":" + JsonEncode(member));
		return "{" + JsonJoin(members) + "}";
	}
	throw { code = "unencodable_value", message = "Cannot encode a value of type " + kind };
}
