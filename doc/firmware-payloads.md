# Firmware payload notes

Use `bundle exec mootool img4 print FILE` on the original IM4P. In Ruby,
`MooTool::Models::IMG4::File.load(path).payload` exposes the original octets
in `data`, decoded bytes in `value`, and metadata in `to_h[:parsed]`.

## Version 1 trust caches

The iBridge 19P4243 restore fixture has two `rtsc` caches with 217 and 213
entries and one `trst` cache with 194. Simulator runtime `gtcd` files use the
same layout. The version below is inside the octet string, independent of
the IM4P description.

| Offset | Size | Field |
| --- | --- | --- |
| 0 | 4 | Little-endian version |
| 4 | 16 | UUID in byte order as displayed |
| 20 | 4 | Little-endian entry count |
| 24 | 22 per entry | 20-byte CDHash, one hash type byte, one flags byte |

All three fixture lengths equal 24 + 22 × count. Their CDHashes are sorted.
`/usr/bin/trustcachectl` refers to CDHashes and UUIDs in its query and unload
commands. It has no offline listing command. The record layout was inferred
from files. Hash types and flags remain numeric. Parsing does not check trust.

## System mtree (msys)

The payload in `Firmware/018-25822-272.dmg.mtree` is a compressed Apple
Archive. `otool -L /usr/bin/aa` shows libParallelCompression and
libAppleArchive. Compare the native listing with MooTool using the following
command from the repository root.

```sh
unzip -p spec/fixtures/InputFixture.ipsw '*.mtree' |
  ruby -ropenssl -e 'STDOUT.write(OpenSSL::ASN1.decode(STDIN.read).value[3].value)' |
  aa list -v
```

* `pbze` starts with a big-endian 64-bit block size after the magic. Each
  block has two big-endian 64-bit lengths, decoded then stored. Equal lengths
  indicate raw bytes. Smaller blocks use LZFSE. Reproduce multiple blocks with
  `aa archive -b 64k -i spec/fixtures/DeviceTree.d49ap.dtre`.
* Each `AA01` entry starts with a little-endian 16-bit header size including
  the magic and size. Fields have a three-byte key and a one-byte encoding.
  Numeric widths are in bytes. P strings have a 16-bit byte length. T times
  have 64-bit seconds and 32-bit nanoseconds. A and B blob lengths occupy
  two and four bytes respectively. Blobs follow the header in field order.
* The decoded fixture has 1,797,273 bytes. After the root directory,
  `digest.db` occupies 1,441,792 bytes at offset 157 and `mtree.txt` occupies
  355,237 bytes at offset 1,442,036. Slice `payload.value` using the offset
  and length in each entry's `DAT` field. Paths are never written to disk.

The decoder covers the field types needed by these archives. Unknown field
encodings and unsupported cache versions produce a parse error in the
metadata. The contents of the digest database and the separate `isys`
root hash payload remain undecoded.
