"""Structural ad-hoc CodeDirectory and page-hash integrity (not Apple trust validation)."""
import hashlib
import struct


def verify_signature(data, offset, size, need):
    raw = data[offset:offset + size]
    need(len(raw) >= 20, "truncated signature superblob")
    magic, length, count = struct.unpack_from(">III", raw)
    need(magic == 0xfade0cc0 and 20 <= length <= len(raw) and 0 < count < 32 and 12 + count * 8 <= length, "invalid/empty signature superblob")
    directories = 0
    slots, ranges = set(), []
    for index in range(count):
        slot, start = struct.unpack_from(">II", raw, 12 + index * 8)
        need(slot not in slots and start >= 12 + count * 8 and start + 8 <= length, "invalid signature index")
        slots.add(slot)
        kind, blobsize = struct.unpack_from(">II", raw, start)
        need(blobsize >= 8 and start + blobsize <= length and all(start + blobsize <= a or start >= b for a, b in ranges), "overlapping/truncated signature blob")
        ranges.append((start, start + blobsize))
        if slot == 0 or 0x1000 <= slot < 0x1006:
            need(kind == 0xfade0c02 and blobsize >= 44, "invalid CodeDirectory")
            cd = raw[start:start + blobsize]
            _, _, version, flags, hash_offset, identifier, special, count_pages, limit = struct.unpack_from(">9I", cd)
            hashsize, hashtype, platform, pagepower = struct.unpack_from(">4B", cd, 36)
            need(version >= 0x20001 and 44 <= identifier < blobsize and b"\0" in cd[identifier:], "invalid signing identifier")
            algorithms = {1: ("sha1", 20), 2: ("sha256", 32), 3: ("sha256", 20), 4: ("sha384", 48)}
            need(hashtype in algorithms and hashsize == algorithms[hashtype][1] and 0 < pagepower <= 16, "unsupported signature hash/page format")
            pagesize = 1 << pagepower
            need(limit == offset and count_pages == (limit + pagesize - 1) // pagesize and count_pages > 0, "unsigned bytes or invalid code limit")
            need(hash_offset >= 44 + special * hashsize and hash_offset + count_pages * hashsize <= blobsize, "invalid signature hash table")
            for page in range(count_pages):
                actual = hashlib.new(algorithms[hashtype][0], data[page * pagesize:min((page + 1) * pagesize, limit)]).digest()[:hashsize]
                expected = cd[hash_offset + page * hashsize:hash_offset + (page + 1) * hashsize]
                need(actual == expected, "Mach-O changed after signing (ABI/header/payload mutation)")
            directories += 1
    need(directories > 0 and 0 in slots, "missing primary CodeDirectory")
