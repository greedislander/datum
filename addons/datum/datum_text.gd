class_name DatumText
extends RefCounted
## Scalar text primitives: the exact int64 text range
## check, packed-array recognition, bounded/name display
## text for possibly-corrupt values, resource-path scheme
## normalization and existence, hex/decimal float text
## emit/parse, and the value-to-text / JSON-safe value
## encoding (value_to_text). DatumTable's same-name statics
## delegate here. Runtime-safe, no editor dependencies, no
## DatumTable references.

## Real plurals in counted text a user reads ("1 row", never "1 row(s)").
## Runtime-safe; the editor's EditorText.plural delegates here so every
## surface (core reports and editor dialogs) counts alike.
static func plural(n: int, one: String, many: String) -> String:
	return one if n == 1 else many

## Canonical-equivalence identity: "café" typed with a
## precomposed é (NFC, most keyboards) and "cafe" + a
## combining acute (NFD, macOS file names, some CSV/JSON
## producers) look identical in every list, yet keyed
## different rows/files/registrations — the exact spoof
## the invisible-character refusals exist to prevent, and
## on a normalizing filesystem the two file names are one
## file. _decomposed() is the NFD form (Hangul syllables
## decompose algorithmically; the table carries every
## other BMP canonical decomposition, generated from the
## Unicode data — hex, so an editor normalizing this file
## cannot rewrite it), with combining marks put in
## canonical order. _identity_key() adds the case fold
## row ids / column names already had. ASCII (the common
## id) short-circuits before any table is built.
static var _decomp_cache := {}
static var _ccc_cache := {}

static func _decomp_map() -> Dictionary:
	if _decomp_cache.is_empty():
		for entry in _DECOMP_DATA.split(";"):
			var eq := entry.find("=")
			var cps: Array = []
			for part in entry.substr(eq + 1).split("."):
				cps.append(part.hex_to_int())
			_decomp_cache[entry.left(eq).hex_to_int()] = cps
	return _decomp_cache

static func _ccc_of(cp: int) -> int:
	if _ccc_cache.is_empty():
		for entry in _CCC_DATA.split(";"):
			var colon := entry.find(":")
			var span := entry.left(colon)
			var dash := span.find("-")
			var lo := span.left(dash).hex_to_int() \
				if dash >= 0 else span.hex_to_int()
			var hi := span.substr(dash + 1).hex_to_int() \
				if dash >= 0 else lo
			for c in range(lo, hi + 1):
				_ccc_cache[c] = entry.substr(colon + 1).to_int()
	return int(_ccc_cache.get(cp, 0))

static func _decomposed(s: String) -> String:
	var ascii := true
	for i in s.length():
		if s.unicode_at(i) >= 128:
			ascii = false
			break
	if ascii: return s
	var map := _decomp_map()
	var cps: Array = []
	for i in s.length():
		var cp := s.unicode_at(i)
		if cp >= 0xAC00 and cp <= 0xD7A3:
			var idx := cp - 0xAC00
			cps.append(0x1100 + idx / 588)
			cps.append(0x1161 + (idx % 588) / 28)
			if idx % 28 > 0:
				cps.append(0x11A7 + idx % 28)
		elif map.has(cp):
			cps.append_array(map[cp])
		else:
			cps.append(cp)
	# Canonical ordering: a run of combining marks sorts
	# (stably) by combining class, so e + acute + dot-below
	# and e + dot-below + acute key alike.
	for i in range(1, cps.size()):
		var j := i
		while j > 0:
			var cur := _ccc_of(int(cps[j]))
			if cur == 0 or _ccc_of(int(cps[j - 1])) <= cur:
				break
			var tmp = cps[j]
			cps[j] = cps[j - 1]
			cps[j - 1] = tmp
			j -= 1
	var out := ""
	for cp in cps:
		out += char(int(cp))
	return out

## Case-folded, decomposed key for a name that must not
## have a look-alike twin (row id, column name, file
## name): Sword/sword and café(NFC)/café(NFD) share it.
static func _identity_key(s: String) -> String:
	# to_lower() alone misses the letters whose uppercase is
	# another letter's uppercase: final sigma (\u03c2, upper
	# \u03a3 like \u03c3), micro sign (\u00b5, upper \u039c
	# like \u03bc) and long s (\u017f, upper S). One file on a
	# case-insensitive filesystem, two keys here, so the twin
	# pair would otherwise land under success.
	return _decomposed(s.to_lower().replace("\u03c2", "\u03c3")
		.replace("\u00b5", "\u03bc").replace("\u017f", "s"))

const _DECOMP_DATA := ("00c0=41.300;00c1=41.301;00c2=41.302;00c3=41.303;00c4=41.308;00c5=41.30a;00c7=43.327;00c8=45.300;"
	+ "00c9=45.301;00ca=45.302;00cb=45.308;00cc=49.300;00cd=49.301;00ce=49.302;00cf=49.308;00d1=4e.303;"
	+ "00d2=4f.300;00d3=4f.301;00d4=4f.302;00d5=4f.303;00d6=4f.308;00d9=55.300;00da=55.301;00db=55.302;"
	+ "00dc=55.308;00dd=59.301;00e0=61.300;00e1=61.301;00e2=61.302;00e3=61.303;00e4=61.308;00e5=61.30a;"
	+ "00e7=63.327;00e8=65.300;00e9=65.301;00ea=65.302;00eb=65.308;00ec=69.300;00ed=69.301;00ee=69.302;"
	+ "00ef=69.308;00f1=6e.303;00f2=6f.300;00f3=6f.301;00f4=6f.302;00f5=6f.303;00f6=6f.308;00f9=75.300;"
	+ "00fa=75.301;00fb=75.302;00fc=75.308;00fd=79.301;00ff=79.308;0100=41.304;0101=61.304;0102=41.306;"
	+ "0103=61.306;0104=41.328;0105=61.328;0106=43.301;0107=63.301;0108=43.302;0109=63.302;010a=43.307;"
	+ "010b=63.307;010c=43.30c;010d=63.30c;010e=44.30c;010f=64.30c;0112=45.304;0113=65.304;0114=45.306;"
	+ "0115=65.306;0116=45.307;0117=65.307;0118=45.328;0119=65.328;011a=45.30c;011b=65.30c;011c=47.302;"
	+ "011d=67.302;011e=47.306;011f=67.306;0120=47.307;0121=67.307;0122=47.327;0123=67.327;0124=48.302;"
	+ "0125=68.302;0128=49.303;0129=69.303;012a=49.304;012b=69.304;012c=49.306;012d=69.306;012e=49.328;"
	+ "012f=69.328;0130=49.307;0134=4a.302;0135=6a.302;0136=4b.327;0137=6b.327;0139=4c.301;013a=6c.301;"
	+ "013b=4c.327;013c=6c.327;013d=4c.30c;013e=6c.30c;0143=4e.301;0144=6e.301;0145=4e.327;0146=6e.327;"
	+ "0147=4e.30c;0148=6e.30c;014c=4f.304;014d=6f.304;014e=4f.306;014f=6f.306;0150=4f.30b;0151=6f.30b;"
	+ "0154=52.301;0155=72.301;0156=52.327;0157=72.327;0158=52.30c;0159=72.30c;015a=53.301;015b=73.301;"
	+ "015c=53.302;015d=73.302;015e=53.327;015f=73.327;0160=53.30c;0161=73.30c;0162=54.327;0163=74.327;"
	+ "0164=54.30c;0165=74.30c;0168=55.303;0169=75.303;016a=55.304;016b=75.304;016c=55.306;016d=75.306;"
	+ "016e=55.30a;016f=75.30a;0170=55.30b;0171=75.30b;0172=55.328;0173=75.328;0174=57.302;0175=77.302;"
	+ "0176=59.302;0177=79.302;0178=59.308;0179=5a.301;017a=7a.301;017b=5a.307;017c=7a.307;017d=5a.30c;"
	+ "017e=7a.30c;01a0=4f.31b;01a1=6f.31b;01af=55.31b;01b0=75.31b;01cd=41.30c;01ce=61.30c;01cf=49.30c;"
	+ "01d0=69.30c;01d1=4f.30c;01d2=6f.30c;01d3=55.30c;01d4=75.30c;01d5=55.308.304;01d6=75.308.304;01d7"
	+ "=55.308.301;01d8=75.308.301;01d9=55.308.30c;01da=75.308.30c;01db=55.308.300;01dc=75.308.300;01de"
	+ "=41.308.304;01df=61.308.304;01e0=41.307.304;01e1=61.307.304;01e2=c6.304;01e3=e6.304;01e6=47.30c;"
	+ "01e7=67.30c;01e8=4b.30c;01e9=6b.30c;01ea=4f.328;01eb=6f.328;01ec=4f.328.304;01ed=6f.328.304;01ee"
	+ "=1b7.30c;01ef=292.30c;01f0=6a.30c;01f4=47.301;01f5=67.301;01f8=4e.300;01f9=6e.300;01fa=41.30a.30"
	+ "1;01fb=61.30a.301;01fc=c6.301;01fd=e6.301;01fe=d8.301;01ff=f8.301;0200=41.30f;0201=61.30f;0202=4"
	+ "1.311;0203=61.311;0204=45.30f;0205=65.30f;0206=45.311;0207=65.311;0208=49.30f;0209=69.30f;020a=4"
	+ "9.311;020b=69.311;020c=4f.30f;020d=6f.30f;020e=4f.311;020f=6f.311;0210=52.30f;0211=72.30f;0212=5"
	+ "2.311;0213=72.311;0214=55.30f;0215=75.30f;0216=55.311;0217=75.311;0218=53.326;0219=73.326;021a=5"
	+ "4.326;021b=74.326;021e=48.30c;021f=68.30c;0226=41.307;0227=61.307;0228=45.327;0229=65.327;022a=4"
	+ "f.308.304;022b=6f.308.304;022c=4f.303.304;022d=6f.303.304;022e=4f.307;022f=6f.307;0230=4f.307.30"
	+ "4;0231=6f.307.304;0232=59.304;0233=79.304;0340=300;0341=301;0343=313;0344=308.301;0374=2b9;037e="
	+ "3b;0385=a8.301;0386=391.301;0387=b7;0388=395.301;0389=397.301;038a=399.301;038c=39f.301;038e=3a5"
	+ ".301;038f=3a9.301;0390=3b9.308.301;03aa=399.308;03ab=3a5.308;03ac=3b1.301;03ad=3b5.301;03ae=3b7."
	+ "301;03af=3b9.301;03b0=3c5.308.301;03ca=3b9.308;03cb=3c5.308;03cc=3bf.301;03cd=3c5.301;03ce=3c9.3"
	+ "01;03d3=3d2.301;03d4=3d2.308;0400=415.300;0401=415.308;0403=413.301;0407=406.308;040c=41a.301;04"
	+ "0d=418.300;040e=423.306;0419=418.306;0439=438.306;0450=435.300;0451=435.308;0453=433.301;0457=45"
	+ "6.308;045c=43a.301;045d=438.300;045e=443.306;0476=474.30f;0477=475.30f;04c1=416.306;04c2=436.306"
	+ ";04d0=410.306;04d1=430.306;04d2=410.308;04d3=430.308;04d6=415.306;04d7=435.306;04da=4d8.308;04db"
	+ "=4d9.308;04dc=416.308;04dd=436.308;04de=417.308;04df=437.308;04e2=418.304;04e3=438.304;04e4=418."
	+ "308;04e5=438.308;04e6=41e.308;04e7=43e.308;04ea=4e8.308;04eb=4e9.308;04ec=42d.308;04ed=44d.308;0"
	+ "4ee=423.304;04ef=443.304;04f0=423.308;04f1=443.308;04f2=423.30b;04f3=443.30b;04f4=427.308;04f5=4"
	+ "47.308;04f8=42b.308;04f9=44b.308;0622=627.653;0623=627.654;0624=648.654;0625=627.655;0626=64a.65"
	+ "4;06c0=6d5.654;06c2=6c1.654;06d3=6d2.654;0929=928.93c;0931=930.93c;0934=933.93c;0958=915.93c;095"
	+ "9=916.93c;095a=917.93c;095b=91c.93c;095c=921.93c;095d=922.93c;095e=92b.93c;095f=92f.93c;09cb=9c7"
	+ ".9be;09cc=9c7.9d7;09dc=9a1.9bc;09dd=9a2.9bc;09df=9af.9bc;0a33=a32.a3c;0a36=a38.a3c;0a59=a16.a3c;"
	+ "0a5a=a17.a3c;0a5b=a1c.a3c;0a5e=a2b.a3c;0b48=b47.b56;0b4b=b47.b3e;0b4c=b47.b57;0b5c=b21.b3c;0b5d="
	+ "b22.b3c;0b94=b92.bd7;0bca=bc6.bbe;0bcb=bc7.bbe;0bcc=bc6.bd7;0c48=c46.c56;0cc0=cbf.cd5;0cc7=cc6.c"
	+ "d5;0cc8=cc6.cd6;0cca=cc6.cc2;0ccb=cc6.cc2.cd5;0d4a=d46.d3e;0d4b=d47.d3e;0d4c=d46.d57;0dda=dd9.dc"
	+ "a;0ddc=dd9.dcf;0ddd=dd9.dcf.dca;0dde=dd9.ddf;0f43=f42.fb7;0f4d=f4c.fb7;0f52=f51.fb7;0f57=f56.fb7"
	+ ";0f5c=f5b.fb7;0f69=f40.fb5;0f73=f71.f72;0f75=f71.f74;0f76=fb2.f80;0f78=fb3.f80;0f81=f71.f80;0f93"
	+ "=f92.fb7;0f9d=f9c.fb7;0fa2=fa1.fb7;0fa7=fa6.fb7;0fac=fab.fb7;0fb9=f90.fb5;1026=1025.102e;1b06=1b"
	+ "05.1b35;1b08=1b07.1b35;1b0a=1b09.1b35;1b0c=1b0b.1b35;1b0e=1b0d.1b35;1b12=1b11.1b35;1b3b=1b3a.1b3"
	+ "5;1b3d=1b3c.1b35;1b40=1b3e.1b35;1b41=1b3f.1b35;1b43=1b42.1b35;1e00=41.325;1e01=61.325;1e02=42.30"
	+ "7;1e03=62.307;1e04=42.323;1e05=62.323;1e06=42.331;1e07=62.331;1e08=43.327.301;1e09=63.327.301;1e"
	+ "0a=44.307;1e0b=64.307;1e0c=44.323;1e0d=64.323;1e0e=44.331;1e0f=64.331;1e10=44.327;1e11=64.327;1e"
	+ "12=44.32d;1e13=64.32d;1e14=45.304.300;1e15=65.304.300;1e16=45.304.301;1e17=65.304.301;1e18=45.32"
	+ "d;1e19=65.32d;1e1a=45.330;1e1b=65.330;1e1c=45.327.306;1e1d=65.327.306;1e1e=46.307;1e1f=66.307;1e"
	+ "20=47.304;1e21=67.304;1e22=48.307;1e23=68.307;1e24=48.323;1e25=68.323;1e26=48.308;1e27=68.308;1e"
	+ "28=48.327;1e29=68.327;1e2a=48.32e;1e2b=68.32e;1e2c=49.330;1e2d=69.330;1e2e=49.308.301;1e2f=69.30"
	+ "8.301;1e30=4b.301;1e31=6b.301;1e32=4b.323;1e33=6b.323;1e34=4b.331;1e35=6b.331;1e36=4c.323;1e37=6"
	+ "c.323;1e38=4c.323.304;1e39=6c.323.304;1e3a=4c.331;1e3b=6c.331;1e3c=4c.32d;1e3d=6c.32d;1e3e=4d.30"
	+ "1;1e3f=6d.301;1e40=4d.307;1e41=6d.307;1e42=4d.323;1e43=6d.323;1e44=4e.307;1e45=6e.307;1e46=4e.32"
	+ "3;1e47=6e.323;1e48=4e.331;1e49=6e.331;1e4a=4e.32d;1e4b=6e.32d;1e4c=4f.303.301;1e4d=6f.303.301;1e"
	+ "4e=4f.303.308;1e4f=6f.303.308;1e50=4f.304.300;1e51=6f.304.300;1e52=4f.304.301;1e53=6f.304.301;1e"
	+ "54=50.301;1e55=70.301;1e56=50.307;1e57=70.307;1e58=52.307;1e59=72.307;1e5a=52.323;1e5b=72.323;1e"
	+ "5c=52.323.304;1e5d=72.323.304;1e5e=52.331;1e5f=72.331;1e60=53.307;1e61=73.307;1e62=53.323;1e63=7"
	+ "3.323;1e64=53.301.307;1e65=73.301.307;1e66=53.30c.307;1e67=73.30c.307;1e68=53.323.307;1e69=73.32"
	+ "3.307;1e6a=54.307;1e6b=74.307;1e6c=54.323;1e6d=74.323;1e6e=54.331;1e6f=74.331;1e70=54.32d;1e71=7"
	+ "4.32d;1e72=55.324;1e73=75.324;1e74=55.330;1e75=75.330;1e76=55.32d;1e77=75.32d;1e78=55.303.301;1e"
	+ "79=75.303.301;1e7a=55.304.308;1e7b=75.304.308;1e7c=56.303;1e7d=76.303;1e7e=56.323;1e7f=76.323;1e"
	+ "80=57.300;1e81=77.300;1e82=57.301;1e83=77.301;1e84=57.308;1e85=77.308;1e86=57.307;1e87=77.307;1e"
	+ "88=57.323;1e89=77.323;1e8a=58.307;1e8b=78.307;1e8c=58.308;1e8d=78.308;1e8e=59.307;1e8f=79.307;1e"
	+ "90=5a.302;1e91=7a.302;1e92=5a.323;1e93=7a.323;1e94=5a.331;1e95=7a.331;1e96=68.331;1e97=74.308;1e"
	+ "98=77.30a;1e99=79.30a;1e9b=17f.307;1ea0=41.323;1ea1=61.323;1ea2=41.309;1ea3=61.309;1ea4=41.302.3"
	+ "01;1ea5=61.302.301;1ea6=41.302.300;1ea7=61.302.300;1ea8=41.302.309;1ea9=61.302.309;1eaa=41.302.3"
	+ "03;1eab=61.302.303;1eac=41.323.302;1ead=61.323.302;1eae=41.306.301;1eaf=61.306.301;1eb0=41.306.3"
	+ "00;1eb1=61.306.300;1eb2=41.306.309;1eb3=61.306.309;1eb4=41.306.303;1eb5=61.306.303;1eb6=41.323.3"
	+ "06;1eb7=61.323.306;1eb8=45.323;1eb9=65.323;1eba=45.309;1ebb=65.309;1ebc=45.303;1ebd=65.303;1ebe="
	+ "45.302.301;1ebf=65.302.301;1ec0=45.302.300;1ec1=65.302.300;1ec2=45.302.309;1ec3=65.302.309;1ec4="
	+ "45.302.303;1ec5=65.302.303;1ec6=45.323.302;1ec7=65.323.302;1ec8=49.309;1ec9=69.309;1eca=49.323;1"
	+ "ecb=69.323;1ecc=4f.323;1ecd=6f.323;1ece=4f.309;1ecf=6f.309;1ed0=4f.302.301;1ed1=6f.302.301;1ed2="
	+ "4f.302.300;1ed3=6f.302.300;1ed4=4f.302.309;1ed5=6f.302.309;1ed6=4f.302.303;1ed7=6f.302.303;1ed8="
	+ "4f.323.302;1ed9=6f.323.302;1eda=4f.31b.301;1edb=6f.31b.301;1edc=4f.31b.300;1edd=6f.31b.300;1ede="
	+ "4f.31b.309;1edf=6f.31b.309;1ee0=4f.31b.303;1ee1=6f.31b.303;1ee2=4f.31b.323;1ee3=6f.31b.323;1ee4="
	+ "55.323;1ee5=75.323;1ee6=55.309;1ee7=75.309;1ee8=55.31b.301;1ee9=75.31b.301;1eea=55.31b.300;1eeb="
	+ "75.31b.300;1eec=55.31b.309;1eed=75.31b.309;1eee=55.31b.303;1eef=75.31b.303;1ef0=55.31b.323;1ef1="
	+ "75.31b.323;1ef2=59.300;1ef3=79.300;1ef4=59.323;1ef5=79.323;1ef6=59.309;1ef7=79.309;1ef8=59.303;1"
	+ "ef9=79.303;1f00=3b1.313;1f01=3b1.314;1f02=3b1.313.300;1f03=3b1.314.300;1f04=3b1.313.301;1f05=3b1"
	+ ".314.301;1f06=3b1.313.342;1f07=3b1.314.342;1f08=391.313;1f09=391.314;1f0a=391.313.300;1f0b=391.3"
	+ "14.300;1f0c=391.313.301;1f0d=391.314.301;1f0e=391.313.342;1f0f=391.314.342;1f10=3b5.313;1f11=3b5"
	+ ".314;1f12=3b5.313.300;1f13=3b5.314.300;1f14=3b5.313.301;1f15=3b5.314.301;1f18=395.313;1f19=395.3"
	+ "14;1f1a=395.313.300;1f1b=395.314.300;1f1c=395.313.301;1f1d=395.314.301;1f20=3b7.313;1f21=3b7.314"
	+ ";1f22=3b7.313.300;1f23=3b7.314.300;1f24=3b7.313.301;1f25=3b7.314.301;1f26=3b7.313.342;1f27=3b7.3"
	+ "14.342;1f28=397.313;1f29=397.314;1f2a=397.313.300;1f2b=397.314.300;1f2c=397.313.301;1f2d=397.314"
	+ ".301;1f2e=397.313.342;1f2f=397.314.342;1f30=3b9.313;1f31=3b9.314;1f32=3b9.313.300;1f33=3b9.314.3"
	+ "00;1f34=3b9.313.301;1f35=3b9.314.301;1f36=3b9.313.342;1f37=3b9.314.342;1f38=399.313;1f39=399.314"
	+ ";1f3a=399.313.300;1f3b=399.314.300;1f3c=399.313.301;1f3d=399.314.301;1f3e=399.313.342;1f3f=399.3"
	+ "14.342;1f40=3bf.313;1f41=3bf.314;1f42=3bf.313.300;1f43=3bf.314.300;1f44=3bf.313.301;1f45=3bf.314"
	+ ".301;1f48=39f.313;1f49=39f.314;1f4a=39f.313.300;1f4b=39f.314.300;1f4c=39f.313.301;1f4d=39f.314.3"
	+ "01;1f50=3c5.313;1f51=3c5.314;1f52=3c5.313.300;1f53=3c5.314.300;1f54=3c5.313.301;1f55=3c5.314.301"
	+ ";1f56=3c5.313.342;1f57=3c5.314.342;1f59=3a5.314;1f5b=3a5.314.300;1f5d=3a5.314.301;1f5f=3a5.314.3"
	+ "42;1f60=3c9.313;1f61=3c9.314;1f62=3c9.313.300;1f63=3c9.314.300;1f64=3c9.313.301;1f65=3c9.314.301"
	+ ";1f66=3c9.313.342;1f67=3c9.314.342;1f68=3a9.313;1f69=3a9.314;1f6a=3a9.313.300;1f6b=3a9.314.300;1"
	+ "f6c=3a9.313.301;1f6d=3a9.314.301;1f6e=3a9.313.342;1f6f=3a9.314.342;1f70=3b1.300;1f71=3b1.301;1f7"
	+ "2=3b5.300;1f73=3b5.301;1f74=3b7.300;1f75=3b7.301;1f76=3b9.300;1f77=3b9.301;1f78=3bf.300;1f79=3bf"
	+ ".301;1f7a=3c5.300;1f7b=3c5.301;1f7c=3c9.300;1f7d=3c9.301;1f80=3b1.313.345;1f81=3b1.314.345;1f82="
	+ "3b1.313.300.345;1f83=3b1.314.300.345;1f84=3b1.313.301.345;1f85=3b1.314.301.345;1f86=3b1.313.342."
	+ "345;1f87=3b1.314.342.345;1f88=391.313.345;1f89=391.314.345;1f8a=391.313.300.345;1f8b=391.314.300"
	+ ".345;1f8c=391.313.301.345;1f8d=391.314.301.345;1f8e=391.313.342.345;1f8f=391.314.342.345;1f90=3b"
	+ "7.313.345;1f91=3b7.314.345;1f92=3b7.313.300.345;1f93=3b7.314.300.345;1f94=3b7.313.301.345;1f95=3"
	+ "b7.314.301.345;1f96=3b7.313.342.345;1f97=3b7.314.342.345;1f98=397.313.345;1f99=397.314.345;1f9a="
	+ "397.313.300.345;1f9b=397.314.300.345;1f9c=397.313.301.345;1f9d=397.314.301.345;1f9e=397.313.342."
	+ "345;1f9f=397.314.342.345;1fa0=3c9.313.345;1fa1=3c9.314.345;1fa2=3c9.313.300.345;1fa3=3c9.314.300"
	+ ".345;1fa4=3c9.313.301.345;1fa5=3c9.314.301.345;1fa6=3c9.313.342.345;1fa7=3c9.314.342.345;1fa8=3a"
	+ "9.313.345;1fa9=3a9.314.345;1faa=3a9.313.300.345;1fab=3a9.314.300.345;1fac=3a9.313.301.345;1fad=3"
	+ "a9.314.301.345;1fae=3a9.313.342.345;1faf=3a9.314.342.345;1fb0=3b1.306;1fb1=3b1.304;1fb2=3b1.300."
	+ "345;1fb3=3b1.345;1fb4=3b1.301.345;1fb6=3b1.342;1fb7=3b1.342.345;1fb8=391.306;1fb9=391.304;1fba=3"
	+ "91.300;1fbb=391.301;1fbc=391.345;1fbe=3b9;1fc1=a8.342;1fc2=3b7.300.345;1fc3=3b7.345;1fc4=3b7.301"
	+ ".345;1fc6=3b7.342;1fc7=3b7.342.345;1fc8=395.300;1fc9=395.301;1fca=397.300;1fcb=397.301;1fcc=397."
	+ "345;1fcd=1fbf.300;1fce=1fbf.301;1fcf=1fbf.342;1fd0=3b9.306;1fd1=3b9.304;1fd2=3b9.308.300;1fd3=3b"
	+ "9.308.301;1fd6=3b9.342;1fd7=3b9.308.342;1fd8=399.306;1fd9=399.304;1fda=399.300;1fdb=399.301;1fdd"
	+ "=1ffe.300;1fde=1ffe.301;1fdf=1ffe.342;1fe0=3c5.306;1fe1=3c5.304;1fe2=3c5.308.300;1fe3=3c5.308.30"
	+ "1;1fe4=3c1.313;1fe5=3c1.314;1fe6=3c5.342;1fe7=3c5.308.342;1fe8=3a5.306;1fe9=3a5.304;1fea=3a5.300"
	+ ";1feb=3a5.301;1fec=3a1.314;1fed=a8.300;1fee=a8.301;1fef=60;1ff2=3c9.300.345;1ff3=3c9.345;1ff4=3c"
	+ "9.301.345;1ff6=3c9.342;1ff7=3c9.342.345;1ff8=39f.300;1ff9=39f.301;1ffa=3a9.300;1ffb=3a9.301;1ffc"
	+ "=3a9.345;1ffd=b4;2000=2002;2001=2003;2126=3a9;212a=4b;212b=41.30a;219a=2190.338;219b=2192.338;21"
	+ "ae=2194.338;21cd=21d0.338;21ce=21d4.338;21cf=21d2.338;2204=2203.338;2209=2208.338;220c=220b.338;"
	+ "2224=2223.338;2226=2225.338;2241=223c.338;2244=2243.338;2247=2245.338;2249=2248.338;2260=3d.338;"
	+ "2262=2261.338;226d=224d.338;226e=3c.338;226f=3e.338;2270=2264.338;2271=2265.338;2274=2272.338;22"
	+ "75=2273.338;2278=2276.338;2279=2277.338;2280=227a.338;2281=227b.338;2284=2282.338;2285=2283.338;"
	+ "2288=2286.338;2289=2287.338;22ac=22a2.338;22ad=22a8.338;22ae=22a9.338;22af=22ab.338;22e0=227c.33"
	+ "8;22e1=227d.338;22e2=2291.338;22e3=2292.338;22ea=22b2.338;22eb=22b3.338;22ec=22b4.338;22ed=22b5."
	+ "338;2329=3008;232a=3009;2adc=2add.338;304c=304b.3099;304e=304d.3099;3050=304f.3099;3052=3051.309"
	+ "9;3054=3053.3099;3056=3055.3099;3058=3057.3099;305a=3059.3099;305c=305b.3099;305e=305d.3099;3060"
	+ "=305f.3099;3062=3061.3099;3065=3064.3099;3067=3066.3099;3069=3068.3099;3070=306f.3099;3071=306f."
	+ "309a;3073=3072.3099;3074=3072.309a;3076=3075.3099;3077=3075.309a;3079=3078.3099;307a=3078.309a;3"
	+ "07c=307b.3099;307d=307b.309a;3094=3046.3099;309e=309d.3099;30ac=30ab.3099;30ae=30ad.3099;30b0=30"
	+ "af.3099;30b2=30b1.3099;30b4=30b3.3099;30b6=30b5.3099;30b8=30b7.3099;30ba=30b9.3099;30bc=30bb.309"
	+ "9;30be=30bd.3099;30c0=30bf.3099;30c2=30c1.3099;30c5=30c4.3099;30c7=30c6.3099;30c9=30c8.3099;30d0"
	+ "=30cf.3099;30d1=30cf.309a;30d3=30d2.3099;30d4=30d2.309a;30d6=30d5.3099;30d7=30d5.309a;30d9=30d8."
	+ "3099;30da=30d8.309a;30dc=30db.3099;30dd=30db.309a;30f4=30a6.3099;30f7=30ef.3099;30f8=30f0.3099;3"
	+ "0f9=30f1.3099;30fa=30f2.3099;30fe=30fd.3099;f900=8c48;f901=66f4;f902=8eca;f903=8cc8;f904=6ed1;f9"
	+ "05=4e32;f906=53e5;f907=9f9c;f908=9f9c;f909=5951;f90a=91d1;f90b=5587;f90c=5948;f90d=61f6;f90e=766"
	+ "9;f90f=7f85;f910=863f;f911=87ba;f912=88f8;f913=908f;f914=6a02;f915=6d1b;f916=70d9;f917=73de;f918"
	+ "=843d;f919=916a;f91a=99f1;f91b=4e82;f91c=5375;f91d=6b04;f91e=721b;f91f=862d;f920=9e1e;f921=5d50;"
	+ "f922=6feb;f923=85cd;f924=8964;f925=62c9;f926=81d8;f927=881f;f928=5eca;f929=6717;f92a=6d6a;f92b=7"
	+ "2fc;f92c=90ce;f92d=4f86;f92e=51b7;f92f=52de;f930=64c4;f931=6ad3;f932=7210;f933=76e7;f934=8001;f9"
	+ "35=8606;f936=865c;f937=8def;f938=9732;f939=9b6f;f93a=9dfa;f93b=788c;f93c=797f;f93d=7da0;f93e=83c"
	+ "9;f93f=9304;f940=9e7f;f941=8ad6;f942=58df;f943=5f04;f944=7c60;f945=807e;f946=7262;f947=78ca;f948"
	+ "=8cc2;f949=96f7;f94a=58d8;f94b=5c62;f94c=6a13;f94d=6dda;f94e=6f0f;f94f=7d2f;f950=7e37;f951=964b;"
	+ "f952=52d2;f953=808b;f954=51dc;f955=51cc;f956=7a1c;f957=7dbe;f958=83f1;f959=9675;f95a=8b80;f95b=6"
	+ "2cf;f95c=6a02;f95d=8afe;f95e=4e39;f95f=5be7;f960=6012;f961=7387;f962=7570;f963=5317;f964=78fb;f9"
	+ "65=4fbf;f966=5fa9;f967=4e0d;f968=6ccc;f969=6578;f96a=7d22;f96b=53c3;f96c=585e;f96d=7701;f96e=844"
	+ "9;f96f=8aaa;f970=6bba;f971=8fb0;f972=6c88;f973=62fe;f974=82e5;f975=63a0;f976=7565;f977=4eae;f978"
	+ "=5169;f979=51c9;f97a=6881;f97b=7ce7;f97c=826f;f97d=8ad2;f97e=91cf;f97f=52f5;f980=5442;f981=5973;"
	+ "f982=5eec;f983=65c5;f984=6ffe;f985=792a;f986=95ad;f987=9a6a;f988=9e97;f989=9ece;f98a=529b;f98b=6"
	+ "6c6;f98c=6b77;f98d=8f62;f98e=5e74;f98f=6190;f990=6200;f991=649a;f992=6f23;f993=7149;f994=7489;f9"
	+ "95=79ca;f996=7df4;f997=806f;f998=8f26;f999=84ee;f99a=9023;f99b=934a;f99c=5217;f99d=52a3;f99e=54b"
	+ "d;f99f=70c8;f9a0=88c2;f9a1=8aaa;f9a2=5ec9;f9a3=5ff5;f9a4=637b;f9a5=6bae;f9a6=7c3e;f9a7=7375;f9a8"
	+ "=4ee4;f9a9=56f9;f9aa=5be7;f9ab=5dba;f9ac=601c;f9ad=73b2;f9ae=7469;f9af=7f9a;f9b0=8046;f9b1=9234;"
	+ "f9b2=96f6;f9b3=9748;f9b4=9818;f9b5=4f8b;f9b6=79ae;f9b7=91b4;f9b8=96b8;f9b9=60e1;f9ba=4e86;f9bb=5"
	+ "0da;f9bc=5bee;f9bd=5c3f;f9be=6599;f9bf=6a02;f9c0=71ce;f9c1=7642;f9c2=84fc;f9c3=907c;f9c4=9f8d;f9"
	+ "c5=6688;f9c6=962e;f9c7=5289;f9c8=677b;f9c9=67f3;f9ca=6d41;f9cb=6e9c;f9cc=7409;f9cd=7559;f9ce=786"
	+ "b;f9cf=7d10;f9d0=985e;f9d1=516d;f9d2=622e;f9d3=9678;f9d4=502b;f9d5=5d19;f9d6=6dea;f9d7=8f2a;f9d8"
	+ "=5f8b;f9d9=6144;f9da=6817;f9db=7387;f9dc=9686;f9dd=5229;f9de=540f;f9df=5c65;f9e0=6613;f9e1=674e;"
	+ "f9e2=68a8;f9e3=6ce5;f9e4=7406;f9e5=75e2;f9e6=7f79;f9e7=88cf;f9e8=88e1;f9e9=91cc;f9ea=96e2;f9eb=5"
	+ "33f;f9ec=6eba;f9ed=541d;f9ee=71d0;f9ef=7498;f9f0=85fa;f9f1=96a3;f9f2=9c57;f9f3=9e9f;f9f4=6797;f9"
	+ "f5=6dcb;f9f6=81e8;f9f7=7acb;f9f8=7b20;f9f9=7c92;f9fa=72c0;f9fb=7099;f9fc=8b58;f9fd=4ec0;f9fe=833"
	+ "6;f9ff=523a;fa00=5207;fa01=5ea6;fa02=62d3;fa03=7cd6;fa04=5b85;fa05=6d1e;fa06=66b4;fa07=8f3b;fa08"
	+ "=884c;fa09=964d;fa0a=898b;fa0b=5ed3;fa0c=5140;fa0d=55c0;fa10=585a;fa12=6674;fa15=51de;fa16=732a;"
	+ "fa17=76ca;fa18=793c;fa19=795e;fa1a=7965;fa1b=798f;fa1c=9756;fa1d=7cbe;fa1e=7fbd;fa20=8612;fa22=8"
	+ "af8;fa25=9038;fa26=90fd;fa2a=98ef;fa2b=98fc;fa2c=9928;fa2d=9db4;fa2e=90de;fa2f=96b7;fa30=4fae;fa"
	+ "31=50e7;fa32=514d;fa33=52c9;fa34=52e4;fa35=5351;fa36=559d;fa37=5606;fa38=5668;fa39=5840;fa3a=58a"
	+ "8;fa3b=5c64;fa3c=5c6e;fa3d=6094;fa3e=6168;fa3f=618e;fa40=61f2;fa41=654f;fa42=65e2;fa43=6691;fa44"
	+ "=6885;fa45=6d77;fa46=6e1a;fa47=6f22;fa48=716e;fa49=722b;fa4a=7422;fa4b=7891;fa4c=793e;fa4d=7949;"
	+ "fa4e=7948;fa4f=7950;fa50=7956;fa51=795d;fa52=798d;fa53=798e;fa54=7a40;fa55=7a81;fa56=7bc0;fa57=7"
	+ "df4;fa58=7e09;fa59=7e41;fa5a=7f72;fa5b=8005;fa5c=81ed;fa5d=8279;fa5e=8279;fa5f=8457;fa60=8910;fa"
	+ "61=8996;fa62=8b01;fa63=8b39;fa64=8cd3;fa65=8d08;fa66=8fb6;fa67=9038;fa68=96e3;fa69=97ff;fa6a=983"
	+ "b;fa6b=6075;fa6c=242ee;fa6d=8218;fa70=4e26;fa71=51b5;fa72=5168;fa73=4f80;fa74=5145;fa75=5180;fa7"
	+ "6=52c7;fa77=52fa;fa78=559d;fa79=5555;fa7a=5599;fa7b=55e2;fa7c=585a;fa7d=58b3;fa7e=5944;fa7f=5954"
	+ ";fa80=5a62;fa81=5b28;fa82=5ed2;fa83=5ed9;fa84=5f69;fa85=5fad;fa86=60d8;fa87=614e;fa88=6108;fa89="
	+ "618e;fa8a=6160;fa8b=61f2;fa8c=6234;fa8d=63c4;fa8e=641c;fa8f=6452;fa90=6556;fa91=6674;fa92=6717;f"
	+ "a93=671b;fa94=6756;fa95=6b79;fa96=6bba;fa97=6d41;fa98=6edb;fa99=6ecb;fa9a=6f22;fa9b=701e;fa9c=71"
	+ "6e;fa9d=77a7;fa9e=7235;fa9f=72af;faa0=732a;faa1=7471;faa2=7506;faa3=753b;faa4=761d;faa5=761f;faa"
	+ "6=76ca;faa7=76db;faa8=76f4;faa9=774a;faaa=7740;faab=78cc;faac=7ab1;faad=7bc0;faae=7c7b;faaf=7d5b"
	+ ";fab0=7df4;fab1=7f3e;fab2=8005;fab3=8352;fab4=83ef;fab5=8779;fab6=8941;fab7=8986;fab8=8996;fab9="
	+ "8abf;faba=8af8;fabb=8acb;fabc=8b01;fabd=8afe;fabe=8aed;fabf=8b39;fac0=8b8a;fac1=8d08;fac2=8f38;f"
	+ "ac3=9072;fac4=9199;fac5=9276;fac6=967c;fac7=96e3;fac8=9756;fac9=97db;faca=97ff;facb=980b;facc=98"
	+ "3b;facd=9b12;face=9f9c;facf=2284a;fad0=22844;fad1=233d5;fad2=3b9d;fad3=4018;fad4=4039;fad5=25249"
	+ ";fad6=25cd0;fad7=27ed3;fad8=9f43;fad9=9f8e;fb1d=5d9.5b4;fb1f=5f2.5b7;fb2a=5e9.5c1;fb2b=5e9.5c2;f"
	+ "b2c=5e9.5bc.5c1;fb2d=5e9.5bc.5c2;fb2e=5d0.5b7;fb2f=5d0.5b8;fb30=5d0.5bc;fb31=5d1.5bc;fb32=5d2.5b"
	+ "c;fb33=5d3.5bc;fb34=5d4.5bc;fb35=5d5.5bc;fb36=5d6.5bc;fb38=5d8.5bc;fb39=5d9.5bc;fb3a=5da.5bc;fb3"
	+ "b=5db.5bc;fb3c=5dc.5bc;fb3e=5de.5bc;fb40=5e0.5bc;fb41=5e1.5bc;fb43=5e3.5bc;fb44=5e4.5bc;fb46=5e6"
	+ ".5bc;fb47=5e7.5bc;fb48=5e8.5bc;fb49=5e9.5bc;fb4a=5ea.5bc;fb4b=5d5.5b9;fb4c=5d1.5bf;fb4d=5db.5bf;"
	+ "fb4e=5e4.5bf")
const _CCC_DATA := ("0300-0314:230;0315:232;0316-0319:220;031a:232;031b:216;031c-0320:220;0321-0322:202;0323-0326:220"
	+ ";0327-0328:202;0329-0333:220;0334-0338:1;0339-033c:220;033d-0344:230;0345:240;0346:230;0347-0349"
	+ ":220;034a-034c:230;034d-034e:220;0350-0352:230;0353-0356:220;0357:230;0358:232;0359-035a:220;035"
	+ "b:230;035c:233;035d-035e:234;035f:233;0360-0361:234;0362:233;0363-036f:230;0483-0487:230;0591:22"
	+ "0;0592-0595:230;0596:220;0597-0599:230;059a:222;059b:220;059c-05a1:230;05a2-05a7:220;05a8-05a9:2"
	+ "30;05aa:220;05ab-05ac:230;05ad:222;05ae:228;05af:230;05b0:10;05b1:11;05b2:12;05b3:13;05b4:14;05b"
	+ "5:15;05b6:16;05b7:17;05b8:18;05b9-05ba:19;05bb:20;05bc:21;05bd:22;05bf:23;05c1:24;05c2:25;05c4:2"
	+ "30;05c5:220;05c7:18;0610-0617:230;0618:30;0619:31;061a:32;064b:27;064c:28;064d:29;064e:30;064f:3"
	+ "1;0650:32;0651:33;0652:34;0653-0654:230;0655-0656:220;0657-065b:230;065c:220;065d-065e:230;065f:"
	+ "220;0670:35;06d6-06dc:230;06df-06e2:230;06e3:220;06e4:230;06e7-06e8:230;06ea:220;06eb-06ec:230;0"
	+ "6ed:220;0711:36;0730:230;0731:220;0732-0733:230;0734:220;0735-0736:230;0737-0739:220;073a:230;07"
	+ "3b-073c:220;073d:230;073e:220;073f-0741:230;0742:220;0743:230;0744:220;0745:230;0746:220;0747:23"
	+ "0;0748:220;0749-074a:230;07eb-07f1:230;07f2:220;07f3:230;07fd:220;0816-0819:230;081b-0823:230;08"
	+ "25-0827:230;0829-082d:230;0859-085b:220;0898:230;0899-089b:220;089c-089f:230;08ca-08ce:230;08cf-"
	+ "08d3:220;08d4-08e1:230;08e3:220;08e4-08e5:230;08e6:220;08e7-08e8:230;08e9:220;08ea-08ec:230;08ed"
	+ "-08ef:220;08f0:27;08f1:28;08f2:29;08f3-08f5:230;08f6:220;08f7-08f8:230;08f9-08fa:220;08fb-08ff:2"
	+ "30;093c:7;094d:9;0951:230;0952:220;0953-0954:230;09bc:7;09cd:9;09fe:230;0a3c:7;0a4d:9;0abc:7;0ac"
	+ "d:9;0b3c:7;0b4d:9;0bcd:9;0c3c:7;0c4d:9;0c55:84;0c56:91;0cbc:7;0ccd:9;0d3b-0d3c:9;0d4d:9;0dca:9;0"
	+ "e38-0e39:103;0e3a:9;0e48-0e4b:107;0eb8-0eb9:118;0eba:9;0ec8-0ecb:122;0f18-0f19:220;0f35:220;0f37"
	+ ":220;0f39:216;0f71:129;0f72:130;0f74:132;0f7a-0f7d:130;0f80:130;0f82-0f83:230;0f84:9;0f86-0f87:2"
	+ "30;0fc6:220;1037:7;1039-103a:9;108d:220;135d-135f:230;1714-1715:9;1734:9;17d2:9;17dd:230;18a9:22"
	+ "8;1939:222;193a:230;193b:220;1a17:230;1a18:220;1a60:9;1a75-1a7c:230;1a7f:220;1ab0-1ab4:230;1ab5-"
	+ "1aba:220;1abb-1abc:230;1abd:220;1abf-1ac0:220;1ac1-1ac2:230;1ac3-1ac4:220;1ac5-1ac9:230;1aca:220"
	+ ";1acb-1ace:230;1b34:7;1b44:9;1b6b:230;1b6c:220;1b6d-1b73:230;1baa-1bab:9;1be6:7;1bf2-1bf3:9;1c37"
	+ ":7;1cd0-1cd2:230;1cd4:1;1cd5-1cd9:220;1cda-1cdb:230;1cdc-1cdf:220;1ce0:230;1ce2-1ce8:1;1ced:220;"
	+ "1cf4:230;1cf8-1cf9:230;1dc0-1dc1:230;1dc2:220;1dc3-1dc9:230;1dca:220;1dcb-1dcc:230;1dcd:234;1dce"
	+ ":214;1dcf:220;1dd0:202;1dd1-1df5:230;1df6:232;1df7-1df8:228;1df9:220;1dfa:218;1dfb:230;1dfc:233;"
	+ "1dfd:220;1dfe:230;1dff:220;20d0-20d1:230;20d2-20d3:1;20d4-20d7:230;20d8-20da:1;20db-20dc:230;20e"
	+ "1:230;20e5-20e6:1;20e7:230;20e8:220;20e9:230;20ea-20eb:1;20ec-20ef:220;20f0:230;2cef-2cf1:230;2d"
	+ "7f:9;2de0-2dff:230;302a:218;302b:228;302c:232;302d:222;302e-302f:224;3099-309a:8")

## JSON.stringify with its one invalid escape repaired:
## Godot writes a vertical tab (U+000B) as \v, which is
## not a JSON escape — its own parser then rejects the
## whole export (a string cell, a table name or a default
## carrying VT made to_json / the CSV schema line / the
## XLSX schema sheet unreadable under a green report).
## Rewrite a bare \v escape to ; an escaped
## backslash before v (literal "\v" text) stays untouched.
static func json_stringify(v: Variant, indent: String = "") -> String:
	var text := JSON.stringify(v, indent)
	if not text.contains("\\v"):
		return text
	var out := ""
	var i := 0
	while i < text.length():
		var ch := text[i]
		if ch == "\\" and i + 1 < text.length():
			if text[i + 1] == "v":
				out += "\\u000b"
			else:
				out += ch + text[i + 1]
			i += 2
		else:
			out += ch
			i += 1
	return out

## One character of a file-name stem built from a user
## name (translation file, suggested
## Save-As name): a Unicode letter, not just ASCII —
## is_valid_identifier() erased every Arabic/CJK/accented
## letter, so an Arabic table name was refused as
## letterless and Arabic translation files collided as
## rows of underscores. TextServer owns the letter
## table; ASCII short-circuits before it.
static func _is_filename_letter(ch: String) -> bool:
	if ch.is_empty(): return false
	var code := ch.unicode_at(0)
	if (code >= 65 and code <= 90) \
			or (code >= 97 and code <= 122):
		return true
	if code < 128: return false
	var ts := TextServerManager.get_primary_interface()
	return ts != null and ts.is_valid_letter(code)

## A combining mark (Arabic harakat, a decomposed accent,
## Indic/Thai vowel signs, variation selectors) or a
## zero-width joiner/non-joiner: not a letter, so the stem
## builders folded it to "_" or dropped it — a diacritic
## table name slug-collided with the plain name, and a
## diacritic table's translation files overwrote the
## underscore spelling's. TextServer has no mark table, so
## the common mark blocks are listed here; callers keep a
## mark only after a kept letter/digit, so a name of bare
## marks still reads as letterless. Ranges are block-wide
## where the block's non-letters are marks/signs (letters
## and digits are judged before this is asked).
static func _is_filename_mark(ch: String) -> bool:
	if ch.is_empty(): return false
	var code := ch.unicode_at(0)
	if code < 0x300: return false
	return (code >= 0x300 and code <= 0x36F) \
		or (code >= 0x483 and code <= 0x489) \
		or (code >= 0x591 and code <= 0x5C7) \
		or (code >= 0x610 and code <= 0x61A) \
		or (code >= 0x64B and code <= 0x65F) \
		or code == 0x670 \
		or (code >= 0x6D6 and code <= 0x6ED) \
		or code == 0x711 \
		or (code >= 0x730 and code <= 0x74A) \
		or (code >= 0x7A6 and code <= 0x7B0) \
		or (code >= 0x7EB and code <= 0x7F3) \
		or (code >= 0x816 and code <= 0x82D) \
		or (code >= 0x859 and code <= 0x85B) \
		or (code >= 0x8D3 and code <= 0x902) \
		or (code >= 0x900 and code <= 0xD7F) \
		or (code >= 0xDCA and code <= 0xDFF) \
		or (code >= 0xE31 and code <= 0xE4E) \
		or (code >= 0xEB1 and code <= 0xECD) \
		or (code >= 0xF18 and code <= 0xF19) \
		or (code >= 0xF35 and code <= 0xF39) \
		or (code >= 0xF71 and code <= 0xFBC) \
		or code == 0xFC6 \
		or (code >= 0x102D and code <= 0x103E) \
		or (code >= 0x1058 and code <= 0x1060) \
		or (code >= 0x1071 and code <= 0x1074) \
		or (code >= 0x1082 and code <= 0x108D) \
		or code == 0x109D \
		or (code >= 0x135D and code <= 0x135F) \
		or (code >= 0x1712 and code <= 0x1714) \
		or (code >= 0x1732 and code <= 0x1734) \
		or (code >= 0x1752 and code <= 0x1753) \
		or (code >= 0x1772 and code <= 0x1773) \
		or (code >= 0x17B4 and code <= 0x17DD) \
		or (code >= 0x180B and code <= 0x180E) \
		or code == 0x18A9 \
		or (code >= 0x1920 and code <= 0x193B) \
		or (code >= 0x1A17 and code <= 0x1A7F) \
		or (code >= 0x1AB0 and code <= 0x1ABE) \
		or (code >= 0x1B00 and code <= 0x1B7F) \
		or (code >= 0x1B80 and code <= 0x1BBF) \
		or (code >= 0x1BE6 and code <= 0x1BF1) \
		or (code >= 0x1C2C and code <= 0x1C37) \
		or (code >= 0x1CD0 and code <= 0x1CFF) \
		or (code >= 0x1DC0 and code <= 0x1DFF) \
		or code == 0x200C or code == 0x200D \
		or (code >= 0x20D0 and code <= 0x20F0) \
		or (code >= 0x2CEF and code <= 0x2CF1) \
		or code == 0x2D7F \
		or (code >= 0x2DE0 and code <= 0x2DFF) \
		or (code >= 0x302A and code <= 0x302D) \
		or (code >= 0x3099 and code <= 0x309A) \
		or (code >= 0xA66F and code <= 0xA6F1) \
		or (code >= 0xA800 and code <= 0xA82F) \
		or (code >= 0xA880 and code <= 0xA8DF) \
		or (code >= 0xA8E0 and code <= 0xA8FF) \
		or (code >= 0xA900 and code <= 0xA92F) \
		or (code >= 0xA930 and code <= 0xA95F) \
		or (code >= 0xA980 and code <= 0xA9DF) \
		or (code >= 0xA9E0 and code <= 0xA9FF) \
		or (code >= 0xAA00 and code <= 0xAA5F) \
		or (code >= 0xAA60 and code <= 0xAA7F) \
		or (code >= 0xAA80 and code <= 0xAADF) \
		or (code >= 0xABE5 and code <= 0xABED) \
		or code == 0xFB1E \
		or (code >= 0xFE00 and code <= 0xFE0F) \
		or (code >= 0xFE20 and code <= 0xFE2F) \
		or code == 0x101FD or code == 0x102E0 \
		or (code >= 0x10376 and code <= 0x1037A) \
		or (code >= 0x10A01 and code <= 0x10A0F) \
		or (code >= 0x10A38 and code <= 0x10A3F) \
		or (code >= 0x10AE5 and code <= 0x10AE6) \
		or (code >= 0x11000 and code <= 0x1107F) \
		or (code >= 0x11080 and code <= 0x110CF) \
		or (code >= 0x11100 and code <= 0x1114F) \
		or (code >= 0x11180 and code <= 0x111DF) \
		or (code >= 0x11200 and code <= 0x1124F) \
		or (code >= 0x11280 and code <= 0x112AF) \
		or (code >= 0x112B0 and code <= 0x112FF) \
		or (code >= 0x11300 and code <= 0x1137F) \
		or (code >= 0x11400 and code <= 0x1147F) \
		or (code >= 0x11480 and code <= 0x114DF) \
		or (code >= 0x11580 and code <= 0x115FF) \
		or (code >= 0x11600 and code <= 0x1165F) \
		or (code >= 0x11680 and code <= 0x116CF) \
		or (code >= 0x11700 and code <= 0x1174F) \
		or (code >= 0x11A00 and code <= 0x11A4F) \
		or (code >= 0x11A50 and code <= 0x11AAF) \
		or (code >= 0x11C00 and code <= 0x11C6F) \
		or (code >= 0x11C70 and code <= 0x11CBF) \
		or (code >= 0x16AF0 and code <= 0x16AF4) \
		or (code >= 0x16B30 and code <= 0x16B36) \
		or (code >= 0x16F8F and code <= 0x16F92) \
		or (code >= 0x1BC9D and code <= 0x1BC9E) \
		or (code >= 0x1D167 and code <= 0x1D169) \
		or (code >= 0x1D173 and code <= 0x1D182) \
		or (code >= 0x1D185 and code <= 0x1D18B) \
		or (code >= 0x1D1AA and code <= 0x1D1AD) \
		or (code >= 0x1D242 and code <= 0x1D244) \
		or (code >= 0x1DA00 and code <= 0x1DAAF) \
		or (code >= 0x1E000 and code <= 0x1E02F) \
		or (code >= 0x1E8D0 and code <= 0x1E8D6) \
		or (code >= 0x1E944 and code <= 0x1E94A) \
		or (code >= 0xE0100 and code <= 0xE01EF)

## ASCII digits plus the common Unicode decimal blocks,
## so a stem keeps its numbers in any script.
static func _is_filename_digit(ch: String) -> bool:
	if ch.is_empty(): return false
	var code := ch.unicode_at(0)
	if code >= 48 and code <= 57: return true
	return (code >= 0x660 and code <= 0x669) \
		or (code >= 0x6F0 and code <= 0x6F9) \
		or (code >= 0x966 and code <= 0x96F) \
		or (code >= 0x9E6 and code <= 0x9EF) \
		or (code >= 0xA66 and code <= 0xA6F) \
		or (code >= 0xAE6 and code <= 0xAEF) \
		or (code >= 0xB66 and code <= 0xB6F) \
		or (code >= 0xBE6 and code <= 0xBEF) \
		or (code >= 0xC66 and code <= 0xC6F) \
		or (code >= 0xCE6 and code <= 0xCEF) \
		or (code >= 0xD66 and code <= 0xD6F) \
		or (code >= 0xDE6 and code <= 0xDEF) \
		or (code >= 0xE50 and code <= 0xE59) \
		or (code >= 0xED0 and code <= 0xED9) \
		or (code >= 0xF20 and code <= 0xF29) \
		or (code >= 0x1040 and code <= 0x1049) \
		or (code >= 0x17E0 and code <= 0x17E9) \
		or (code >= 0x1810 and code <= 0x1819) \
		or (code >= 0x1946 and code <= 0x194F) \
		or (code >= 0x19D0 and code <= 0x19D9) \
		or (code >= 0x1A80 and code <= 0x1A89) \
		or (code >= 0x1A90 and code <= 0x1A99) \
		or (code >= 0x1B50 and code <= 0x1B59) \
		or (code >= 0x1BB0 and code <= 0x1BB9) \
		or (code >= 0x1C40 and code <= 0x1C49) \
		or (code >= 0x1C50 and code <= 0x1C59) \
		or (code >= 0xA620 and code <= 0xA629) \
		or (code >= 0xA8D0 and code <= 0xA8D9) \
		or (code >= 0xA900 and code <= 0xA909) \
		or (code >= 0xA9D0 and code <= 0xA9D9) \
		or (code >= 0xA9F0 and code <= 0xA9F9) \
		or (code >= 0xAA50 and code <= 0xAA59) \
		or (code >= 0xABF0 and code <= 0xABF9) \
		or (code >= 0xFF10 and code <= 0xFF19)

## Windows device names cannot be files, extension or
## not (CON.tres included): the suggested Save-As name
## already suffixes them; every stem builder shares
## this one check now.
static func _is_windows_device_stem(stem: String) -> bool:
	var upper := stem.to_upper()
	if upper in ["CON", "PRN", "AUX", "NUL"]:
		return true
	return upper.length() == 4 \
		and (upper.begins_with("COM")
			or upper.begins_with("LPT")) \
		and upper[3].is_valid_int()

## Cut a stem to a UTF-8 byte budget on a character
## boundary: file-system component limits count bytes,
## so a character cap alone let a 100-character CJK
## stem (300 bytes) through to a generic save failure.
static func _truncate_utf8_bytes(s: String,
		max_bytes: int) -> String:
	if s.to_utf8_buffer().size() <= max_bytes:
		return s
	var out := ""
	var used := 0
	for i in s.length():
		var code := s.unicode_at(i)
		var width := 1 if code < 0x80 else \
			2 if code < 0x800 else \
			3 if code < 0x10000 else 4
		if used + width > max_bytes: break
		used += width
		out += s[i]
	return out

## Exact int64 range check for a valid-int string. String.to_int() wraps
## silently past the limits (9223372036854775808 -> -9223372036854775808).
static func _int_string_in_range(s: String) -> bool:
	var digits := s.trim_prefix("+").trim_prefix("-").lstrip("0")
	if digits.is_empty(): return true
	if digits.length() != 19: return digits.length() < 19
	return digits <= ("9223372036854775808" if s.begins_with("-") else "9223372036854775807")

static func _is_packed_array(v: Variant) -> bool:
	return typeof(v) in [TYPE_PACKED_BYTE_ARRAY, TYPE_PACKED_INT32_ARRAY,
		TYPE_PACKED_INT64_ARRAY, TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY,
		TYPE_PACKED_STRING_ARRAY, TYPE_PACKED_VECTOR2_ARRAY, TYPE_PACKED_VECTOR3_ARRAY,
		TYPE_PACKED_COLOR_ARRAY, TYPE_PACKED_VECTOR4_ARRAY]

## Short display text for error messages: str() of a cyclic
## Array/Dictionary prints an engine ERROR and expands to
## kilobytes, and a huge corrupt cell did the same to every
## validate() issue naming it. Containers show a few bounded
## entries; long text is truncated. Never use for stored data.
static func _bounded_text(v: Variant, depth: int = 0) -> String:
	if v is Array or _is_packed_array(v):
		if depth >= 3: return "[...]"
		# Index in place, never Array(v): converting the
		# whole packed cell to show four entries cost ~89 ms
		# per megabyte of bytes, so the error naming a huge
		# packed cell stalled (or OOMed) instead of bounding.
		var count: int = v.size()
		var parts: Array = []
		for i in mini(count, 4):
			parts.append(_bounded_text(v[i], depth + 1))
		if count > 4: parts.append("…")
		return "[" + ", ".join(parts) + "]"
	if v is Dictionary:
		if depth >= 3: return "{...}"
		var parts: Array = []
		# Iterate in place and stop after four entries:
		# keys()/values() copied both whole arrays (a
		# million-entry corrupt dict cost ~200 ms) to show
		# four. A container key cannot be hashed for its
		# value (a cyclic one prints a recursive_hash
		# ERROR), so that rare shape falls back to the
		# by-index keys()/values() read — but only for a
		# small dict: in a huge one that fallback copied
		# both whole arrays again (~70 ms at a million
		# entries) to name an error, so the value shows
		# as "…" there instead.
		var shown := 0
		for k in v:
			if shown >= 4: break
			if k is Array or k is Dictionary:
				if (v as Dictionary).size() > 64:
					parts.append("%s: …"
						% _bounded_text(k, depth + 1))
					shown += 1
					continue
				var keys: Array = (v as Dictionary).keys()
				var dvals: Array = (v as Dictionary).values()
				parts.clear()
				for i in mini(keys.size(), 4):
					parts.append("%s: %s" % [
						_bounded_text(keys[i], depth + 1),
						_bounded_text(dvals[i], depth + 1)])
				shown = mini(keys.size(), 4)
				break
			parts.append("%s: %s" % [_bounded_text(k, depth + 1),
				_bounded_text((v as Dictionary)[k], depth + 1)])
			shown += 1
		if (v as Dictionary).size() > 4: parts.append("…")
		return "{" + ", ".join(parts) + "}"
	var s := str(v)
	return s if s.length() <= 80 else s.left(80) + "…"

## Name/id/type text from possibly-corrupt schema: scalars keep
## their str() form (an int id reads "5"), containers get the
## bounded form instead of str()'s engine ERROR + expansion.
static func _name_text(v: Variant) -> String:
	return str(v) if v is String or v is StringName or v is int \
		or v is float or v is bool else _bounded_text(v)

## Scheme spellings of the same file, as Datum._key already
## accepts for table paths: "RES://…", "res:/…" and "res:…" are
## "res://…" (likewise user/uid). A pasted ref_table or resource
## cell in one of those spellings read as a missing file here —
## ref_ids empty, resolve_ref {}, validate "not found" — while
## the relative and backslash spellings of the same path worked.
## Only the scheme is rewritten; the rest keeps its case, and a
## relative path stays relative (resource-cell validation still
## requires the res:// form).
## One pasted-path spelling for every file door: strip
## surrounding spaces, backslashes to slashes, and the
## short scheme forms ("user:/x", "res:x") to "user://x"
## — the cleaning save_binary / save_translations /
## validate_folder already did inline. Doors that skipped
## it wrote a spaced output dir into a literal relative
## "user:" folder inside the project under ok=true (the
## file invisible in the intended dir), read a spaced
## table path as already gone, and refused a
## spaced exporter path on its extension.

## Why a pasted shell/OS spelling is not a file door path, "" when it is
## one. "~/data/items.tres", "$HOME/...", "${HOME}/..." and
## "%USERPROFILE%\\..." name a folder only a shell expands; Godot does not,
## so the doors would canonicalize them into a literal "~" / "$HOME" /
## "%USERPROFILE%" folder inside the project under success, the file
## invisible where the caller named it. A drive-relative "C:items.tres"
## would likewise land as a literal project file here and names the current
## folder on that drive on Windows; a drive path "C:/..." on Linux/macOS
## would reach make_dir_recursive for engine ERROR spam plus a generic
## error; a UNC "//server/share/..." would collapse to "/server/share/..."
## in the runtime key (the local drive root on Windows, a different file
## from the share the save door writes), and the extended/device namespaces
## ("//?/C:/...", "//./pipe/...") would fail the same generic way. Only the
## first component judges: an explicit literal "res://~/..." or
## "data/$HOME/..." still saves, a drive path still works on Windows, and a
## UNC share keeps its "//" identity there.
static func _path_spelling_issue(path: String) -> String:
	var p := path.strip_edges().replace("\\", "/")
	if p.is_empty():
		return ""
	if p.begins_with("//?/") or p.begins_with("//./"):
		return "extended/device namespace path is not supported; use a plain C:/ or //server/share path: " + path
	if p.begins_with("//") and p.length() > 2 and p[2] != "/":
		if OS.get_name() != "Windows":
			return "UNC network path is not a file path on %s; use a mounted absolute path, res:// or user://: %s" % [OS.get_name(), path]
		return ""
	if p.length() >= 2 and p[1] == ":" \
			and ((p[0] >= "a" and p[0] <= "z") \
			or (p[0] >= "A" and p[0] <= "Z")):
		if p.length() == 2 or p[2] != "/":
			return "drive-relative path names a file relative to the current folder on that drive, which Godot does not track; use %s:/..., res:// or user://: %s" % [p[0], path]
		if OS.get_name() != "Windows":
			return "Windows drive path is not a file path on %s; use res://, user:// or an absolute path: %s" % [OS.get_name(), path]
		return ""
	var first := p.split("/")[0]
	var tilde_user := first.length() > 1 and first.begins_with("~")
	if tilde_user:
		for i in range(1, first.length()):
			var ch := first[i]
			if not ((ch >= "a" and ch <= "z") \
					or (ch >= "A" and ch <= "Z") \
					or (ch >= "0" and ch <= "9") \
					or ch in "_.-"):
				tilde_user = false
				break
	if first == "~" or tilde_user:
		return "tilde path is not expanded by Godot; use res://, user:// or an absolute path: " + path
	var env_name := ""
	if first.begins_with("${") and first.ends_with("}"):
		env_name = first.substr(2, first.length() - 3)
	elif first.begins_with("$"):
		env_name = first.substr(1)
	elif first.length() > 2 and first.begins_with("%") \
			and first.ends_with("%"):
		env_name = first.substr(1, first.length() - 2)
	if env_name != "" and env_name.is_valid_identifier():
		return "environment-variable path is not expanded by Godot; use res://, user:// or an absolute path: " + path
	return ""

static func _clean_path(path: String) -> String:
	# simplify_path folds "//", "/./" and "sub/../" spellings
	# to the one canonical path: save_table_file adopted
	# "user://a//t.tres" as the table's identity while
	# Datum.table("user://a/t.tres") loaded a second
	# live copy of the same file, and the two silently
	# clobbered each other on save. Every file door that
	# cleans a path now agrees on the spelling (the runtime
	# _key and the relationships normaliser already did).
	# A relative spelling ("items.tres", "./items.tres")
	# names the res:// file load() resolves it against, so
	# it canonicalizes to that spelling too: the save doors
	# wrote res://items.tres but adopted "items.tres" as the
	# identity, forking the table from its canonical path,
	# and the XLSX / extension reports named a relative path
	# for a res:// file. Absolute and unknown-scheme paths
	# stay as written.
	var clean := _normalize_resource_path(
		path.strip_edges().replace("\\", "/"))
	# An unexpanded shell/OS spelling stays as written so
	# _scheme_issue can refuse it by name: prefixing res://
	# (or simplify_path folding "$HOME/../x" to "x") turned
	# it into a literal project folder under success. A UNC
	# share on Windows keeps its "//" (simplify_path alone
	# collapsed it to the local drive root).
	if _path_spelling_issue(clean) != "":
		return clean
	if clean.begins_with("//"):
		return "//" + clean.substr(2).simplify_path()
	if clean != "" and not clean.contains("://") \
			and not clean.begins_with("/") \
			and not (clean.length() > 1 and clean[1] == ":"):
		clean = "res://" + clean
	return clean.simplify_path() if clean != "" else clean

## Why a "scheme://" path is not a file door path, "" when
## it is one (res://, user://, a Windows drive "C://", or
## no scheme at all). A non-file scheme (http://, file://,
## a typo'd res2://) reached FileAccess as a relative path
## and every write door landed it in a literal "<scheme>:"
## folder inside the project under success, the read doors
## then reading that literal folder back; a uid:// write
## destination spammed engine ERRORs for a generic refusal.
## A registered uid:// still reads (for_write refuses it:
## it names an existing resource, not a file to write).
static func _scheme_issue(path: String,
		for_write: bool = false) -> String:
	var spelling_issue := _path_spelling_issue(path)
	if spelling_issue != "":
		return spelling_issue
	var at := path.find("://")
	if at <= 0:
		return ""
	var scheme := path.left(at).to_lower()
	if scheme in ["res", "user"]:
		return ""
	if scheme.length() == 1 and scheme >= "a" and scheme <= "z":
		return ""  # a Windows drive spelling, "C://..."
	for i in scheme.length():
		var ch := scheme[i]
		if not ((ch >= "a" and ch <= "z")
				or (ch >= "0" and ch <= "9")
				or ch in "+.-"):
			return ""  # not a scheme; the name checks judge it
	if scheme[0] >= "0" and scheme[0] <= "9":
		return ""
	if scheme == "uid":
		if for_write:
			return "uid:// names an existing resource, not a file to write; save to its res:// path instead: " + path
		var id := ResourceUID.text_to_id(path)
		if id < 0 or not ResourceUID.has_id(id):
			return "uid:// path is not a registered resource uid: " + path
		return ""
	return "path scheme '%s://' is not a file path; use res://, user:// or an absolute path: %s" % [scheme, path]

static func _normalize_resource_path(path: String) -> String:
	var lower := path.to_lower()
	for scheme in ["res", "user", "uid"]:
		if lower.begins_with(scheme + "://"):
			return scheme + "://" + path.substr(scheme.length() + 3)
		if scheme != "uid" and lower.begins_with(scheme + ":/"):
			return scheme + "://" + path.substr(scheme.length() + 2)
		if scheme != "uid" and lower.begins_with(scheme + ":"):
			return scheme + "://" + path.substr(scheme.length() + 1)
	return path

## True when a path climbs above the project: "res://../x",
## "res://data/../../x", and the scheme-less "../x" the
## runtime canonicalizes to the same escape. simplify_path()
## keeps a leading "../" and FileAccess follows it out of
## the project, so the runtime layer refuses these spellings
## by name (Datum._escapes_project) — but the DatumTable /
## DatumXlsx file doors wrote through them under success
## (save_binary("res://../evil.datum") returned ""). user://
## and absolute paths are documented doors and stay allowed;
## only the climb above res:// is refused.
static func _escapes_project(path: String) -> bool:
	var p := _normalize_resource_path(
		path.strip_edges().replace("\\", "/"))
	if _path_spelling_issue(p) != "":
		return false  # the spelling refusal names it
	var rest := ""
	if p.begins_with("res://"):
		rest = p.substr(6)
	elif p.contains("://") or p.begins_with("/") \
			or (p.length() > 1 and p[1] == ":"):
		return false
	else:
		rest = p
	rest = rest.simplify_path()
	return rest == ".." or rest.begins_with("../")

## Real path with every symlink component resolved (the
## longest existing prefix; components past it do not exist
## yet and are appended lexically, "." / ".." folded against
## the resolved prefix). "" on a link loop. Mirrors
## Datum._canonical_dir, but component-wise so a ".."
## after a link folds against the link's real target.
static func _real_path(abs_path: String) -> String:
	var pending: Array = []
	for seg in abs_path.replace("\\", "/").split("/"):
		if seg != "":
			pending.append(seg)
	var resolved: Array = []  # real components, no links left
	var links := 0
	while not pending.is_empty():
		var seg := str(pending.pop_front())
		if seg == ".":
			continue
		if seg == "..":
			if not resolved.is_empty() \
					and not str(resolved[resolved.size() - 1]).ends_with(":"):
				resolved.remove_at(resolved.size() - 1)
			continue
		var candidate := "/" + "/".join(resolved + [seg]) \
			if resolved.is_empty() \
				or not str(resolved[0]).ends_with(":") \
			else "/".join(resolved + [seg])
		var probe := DirAccess.open(candidate.get_base_dir())
		if probe != null and probe.is_link(candidate):
			links += 1
			if links > 40:
				return ""
			var target := probe.read_link(candidate) \
				.replace("\\", "/")
			var target_segs: Array = []
			for tseg in target.split("/"):
				if tseg != "":
					target_segs.append(tseg)
			if target.begins_with("/") or (target.length() > 1
					and target[1] == ":"):
				resolved.clear()
			# Relative targets resolve against the link's
			# parent, which is exactly `resolved` here.
			target_segs.append_array(pending)
			pending = target_segs
			continue
		resolved.append(seg)
	if resolved.is_empty():
		return "/"
	if str(resolved[0]).ends_with(":"):
		return "/".join(resolved)
	return "/" + "/".join(resolved)

## True when a res:// / user:// / absolute path's real
## location is inside the project, following symlinked
## folders: a user:// link into res:// is a project file
## in another spelling, and a link loop (unresolvable)
## counts as inside so callers refuse rather than follow.
## Relative and unknown-scheme paths answer false; their
## callers refuse those spellings themselves.
static func _resolves_into_project(path: String) -> bool:
	var clean := _clean_path(path)
	var abs_path := ""
	if clean.begins_with("res://") \
			or clean.begins_with("user://"):
		abs_path = ProjectSettings.globalize_path(clean)
	elif clean.begins_with("/") \
			or (clean.length() > 1 and clean[1] == ":"):
		abs_path = clean
	else:
		return false
	var root := _real_path(
		ProjectSettings.globalize_path("res://"))
	var dest := _real_path(abs_path)
	if root == "" or dest == "":
		return true
	var root_cmp := root.to_lower() \
		if OS.get_name() in ["Windows", "macOS"] else root
	var dest_cmp := dest.to_lower() \
		if OS.get_name() in ["Windows", "macOS"] else dest
	return root_cmp == "/" or dest_cmp == root_cmp \
		or dest_cmp.begins_with(root_cmp + "/")

## ResourceLoader.exists() prints an engine ERROR for an
## unrecognized uid:// path, so a hand-edited invalid uid made
## validate()/resolve/runtime reads look like an addon crash.
## Resolve the uid first; only a registered uid reaches exists().
static func _resource_exists(path: String) -> bool:
	path = _normalize_resource_path(path)
	if _scheme_issue(path) != "":
		return false
	var resolved := path
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if id < 0 or not ResourceUID.has_id(id):
			return false
		resolved = ResourceUID.get_id_path(id)
	if not ResourceLoader.exists(resolved):
		return false
	# ResourceLoader.exists() also answers true for a file
	# deleted since it was loaded (the resource cache still
	# holds it): reload_table() then spammed engine ERRORs
	# loading the ghost, and table() after clear_cache()
	# resurrected the stale cached table instead of reading
	# the file as missing. Judge real files by the
	# filesystem. res:// in an exported game is exempt: the
	# PCK is immutable (nothing can be deleted from it) and
	# remapped resources have no file at their res:// path.
	if resolved.begins_with("res://") \
			and not OS.has_feature("editor"):
		return true
	if resolved.begins_with("res://") \
			or resolved.begins_with("user://") \
			or resolved.begins_with("/") \
			or (resolved.length() > 1 and resolved[1] == ":"):
		return FileAccess.file_exists(resolved)
	return true

## One identity for a file reached through a symbolic link:
## "user://scan/link.tres" -> "real.tres" and the real path
## spelled two live cache copies, so editing/saving through
## one and then saving the stale other silently clobbered
## the first edit under success (the spelling forks _clean_path
## folds, one level down). A path with a link component
## canonicalizes to its target, mapped back under res:// /
## user:// when the target lives there (a user:// link into
## the project is the res:// file, and vice versa), else the
## absolute target. No link component = the path unchanged
## (an absolute path under res:// / user:// maps to that
## scheme spelling, the same identity).
## (exported res:// remaps included); a link loop stays as
## written for the caller's own refusal.
static var _root_real_cache := {}
static func _root_real(scheme: String) -> String:
	if not _root_real_cache.has(scheme):
		var root := ProjectSettings.globalize_path(
			scheme + "://").replace("\\", "/").simplify_path()
		_root_real_cache[scheme] = _real_path(root)
	return str(_root_real_cache[scheme])
static func _canonical_file_path(path: String) -> String:
	if path.begins_with("//"):
		# A UNC share keeps its "//" identity; resolving it
		# component-wise collapsed it to the local root.
		return path
	var scheme := ""
	var abs_path := ""
	for cand in ["res", "user"]:
		if path.begins_with(cand + "://"):
			scheme = cand
			abs_path = ProjectSettings.globalize_path(path)
			break
	if scheme == "":
		if path.begins_with("/") or (path.length() > 1 \
				and path[1] == ":"):
			abs_path = path
		else:
			return path
	abs_path = abs_path.replace("\\", "/").simplify_path()
	var real := _real_path(abs_path)
	if real == "":
		return path
	# An absolute spelling of a res:// / user:// file is that
	# file too: it forked the cache from the scheme spelling
	# exactly like a link did, so it maps back below even
	# with no link component.
	if real == abs_path and scheme != "":
		return path
	var ci := OS.get_name() in ["Windows", "macOS"]
	for cand in ["res", "user"]:
		var root := _root_real(cand)
		if root == "":
			continue
		var real_cmp := real.to_lower() if ci else real
		var root_cmp := root.to_lower() if ci else root
		if real_cmp == root_cmp:
			return cand + "://"
		if root_cmp == "/" or real_cmp.begins_with(root_cmp + "/"):
			var rel := real.substr(root.length()).lstrip("/")
			return cand + "://" + rel
	return real if real != abs_path else path

## The res:// path a uid:// path names, or the path itself
## (scheme spelling normalized, as _resource_exists sees it).
static func _resolved_resource_path(path: String) -> String:
	path = _normalize_resource_path(path)
	if path.begins_with("uid://"):
		var id := ResourceUID.text_to_id(path)
		if id >= 0 and ResourceUID.has_id(id):
			return _canonical_file_path(
				ResourceUID.get_id_path(id))
	if _path_spelling_issue(path) != "" \
			or path.begins_with("//"):
		return path  # refused by name / UNC identity kept
	# Canonical spelling, like _clean_path: this is the
	# identity a save adopts and the ref-cache key, so a
	# "//", "/./" or relative spelling must not fork either
	# (a relative path names the res:// file).
	if path != "" and not path.contains("://") \
			and not path.begins_with("/") \
			and not (path.length() > 1 and path[1] == ":"):
		path = "res://" + path
	if path == "":
		return path
	path = path.simplify_path()
	# A climb above res:// keeps its spelling: canonicalizing
	# it to the absolute parent would defeat the escape
	# refusals that judge this identity.
	if _escapes_project(path):
		return path
	return _canonical_file_path(path)

## True when two path spellings name the same file on disk:
## a hard link (a.tres/b.tres, one inode) or a bind-mounted
## folder is the same table under a second name, where
## _canonical_file_path only folds symlinks and spelling
## variants — the two names forked the runtime cache, scans
## counted the file twice, and an atomic rename over one
## name silently broke the link. DirAccess.is_equivalent is
## the engine's same-file test (device + inode); spellings
## resolve first so uid:// / relative / symlinked forms of
## one name compare equal too. A missing file is equivalent
## to nothing, not even itself spelled another way.
static var _same_file_aliases := {}
static func _same_file(a: String, b: String) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	var ra := _resolved_resource_path(a.strip_edges())
	var rb := _resolved_resource_path(b.strip_edges())
	if ra == rb:
		return FileAccess.file_exists(ra) \
			or DirAccess.dir_exists_absolute(ra)
	var dir := DirAccess.open(ra.get_base_dir() \
		if ra.get_base_dir() != "" else ".")
	if dir == null:
		dir = DirAccess.open(".")
	var same := dir != null and dir.is_equivalent(ra, rb)
	if same:
		# Remember the pair: a hard link into another
		# folder is invisible to the atomic writer's
		# sibling scan, but once any door has seen both
		# names the writer can still keep the link.
		if _same_file_aliases.size() > 512:
			_same_file_aliases.clear()
		_same_file_aliases[ra] = rb
		_same_file_aliases[rb] = ra
	return same

## True when an already-seen second name still names the
## same file as `path` (see _same_file).
static func _known_same_file_alias(path: String) -> bool:
	var resolved := _resolved_resource_path(path.strip_edges())
	var alias := str(_same_file_aliases.get(resolved, ""))
	return alias != "" and alias != resolved \
		and _same_file(alias, resolved)

## Hex float text (0x1.999999999999ap-4): the exact binary value.
## Godot's decimal parser is not correctly rounded — for a few percent
## of doubles no short decimal text parses back to the same value
## (verified on random doubles), so _float_text falls back to this
## form and coerce parses it back bit-exactly, denormals included.
static func _hex_float_text(v: float) -> String:
	var bytes := PackedByteArray(); bytes.resize(8); bytes.encode_double(0, v)
	var bits: int = bytes.decode_u64(0)
	var sign := "-" if bits < 0 else ""
	var exp := int((bits >> 52) & 0x7ff)
	var frac: int = bits & ((1 << 52) - 1)
	if exp == 0:
		return "%s0x0.%013xp-1022" % [sign, frac]
	return "%s0x1.%013xp%d" % [sign, frac, exp - 1023]

## True for decimal float text whose exponent marker carries
## no digits ("1e", "1e+", ".5e", "5.e"): Godot's
## is_valid_float() accepts these and to_float() reads ".5e"
## as 5.0 (not 0.5), so a truncated spreadsheet cell stored
## a value ten times the written one with ok=true. Hex float
## text is not decimal and never counts here.
static func _float_text_dangling_exponent(s: String) -> bool:
	var body := _float_text_body(s.strip_edges())
	if body.to_lower().begins_with("0x"): return false
	var e_at := body.to_lower().find("e")
	if e_at < 0: return false
	var exp_rest := body.substr(e_at + 1) \
		.trim_prefix("-").trim_prefix("+")
	return exp_rest.is_empty() \
		or not exp_rest.is_valid_int()

## Parse decimal or hex float text. {ok, value}; refuses overflow to inf and
## underflow to 0 ("1e-999" would otherwise silently become 0.0, with an
## engine warning; a nonzero mantissa that flushes is an error the caller
## can report, not a value change nobody sees), and a dangling exponent
## marker (see above). Float text past its one optional sign. Stripping "-"
## and then "+" would accept "-+0x1.0p0" as -1.0 on the hex path while
## "-+1.5" and "+-0x1.0p0" are refused.
static func _float_text_body(t: String) -> String:
	return t.substr(1) if t.begins_with("-") \
		or t.begins_with("+") else t

static func _parse_float_text(s: String) -> Dictionary:
	var t := s.strip_edges()
	var body := _float_text_body(t)
	if body.to_lower().begins_with("0x"):
		var rest := body.substr(2)
		var p_at := rest.to_lower().find("p")
		if p_at < 0: return {"ok": false, "value": 0.0}
		var mant := rest.substr(0, p_at)
		var exp_text := rest.substr(p_at + 1)
		if not exp_text.is_valid_int() or mant.length() < 3 or mant[1] != ".":
			return {"ok": false, "value": 0.0}
		var frac_hex := mant.substr(2)
		if frac_hex.is_empty() or frac_hex.length() > 13 \
				or not mant[0].is_valid_hex_number() or not frac_hex.is_valid_hex_number():
			return {"ok": false, "value": 0.0}
		var mant_int: int = mant[0].hex_to_int() << 52
		mant_int |= frac_hex.hex_to_int() << (52 - 4 * frac_hex.length())
		# to_int() on a 20-digit exponent prints an engine ERROR;
		# anything past 4 digits is out of range anyway.
		if exp_text.trim_prefix("-").trim_prefix("+").lstrip("0").length() > 4:
			return {"ok": false, "value": 0.0}
		var p_exp := exp_text.to_int()
		if p_exp < -1200 or p_exp > 1200: return {"ok": false, "value": 0.0}
		# Scale in chunks: pow(2, p-52) underflows to 0 for
		# p < -1022, refusing equivalent spellings of subnormals
		# (0x1.0000000000000p-1074 is the min subnormal, which
		# the emitted 0x0.0000000000001p-1022 form parses fine).
		# Chunked power-of-two scaling is exact until the final
		# chunk, so representable values stay bit-exact.
		var v := float(mant_int)
		var scale_exp := p_exp - 52
		while scale_exp > 0:
			var step := mini(scale_exp, 512)
			v *= pow(2.0, float(step)); scale_exp -= step
		while scale_exp < 0:
			var step := maxi(scale_exp, -512)
			v *= pow(2.0, float(step)); scale_exp -= step
		if t.begins_with("-"): v = -v
		if mant_int != 0 and (v == 0.0 or not is_finite(v)):
			return {"ok": false, "value": 0.0}
		return {"ok": true, "value": v}
	if not t.is_valid_float() or _float_text_dangling_exponent(t):
		return {"ok": false, "value": 0.0}
	# Absurd exponents and long mantissas: to_float() prints
	# an engine WARNING past ~1e500 (a 2000-digit plain
	# integer, a compensating 0.000…1e600) and reads 0e999
	# as inf / the compensating form as NaN. Decide from the
	# effective decimal exponent (first significant digit)
	# instead, and parse a normalized d.dddde<eff> spelling
	# when the written form is long or its exponent huge;
	# near the double boundary to_float() still has the
	# final say.
	var e_at := body.to_lower().find("e")
	var parse_text := t
	if e_at >= 0 or t.length() > 40:
		var mantissa := body if e_at < 0 else body.substr(0, e_at)
		var digits := mantissa.replace(".", "")
		var first_sig := -1
		for i in digits.length():
			if digits[i] >= "1" and digits[i] <= "9":
				first_sig = i; break
		if first_sig < 0:  # 0e999 is 0, sign included (-0.0 literal loses it)
			return {"ok": true, "value": "-0.0".to_float() if t.begins_with("-") else 0.0}
		var point_at := mantissa.find(".")
		if point_at < 0: point_at = mantissa.length()
		var exp_val := 0
		if e_at >= 0:
			var exp_text := body.substr(e_at + 1)
			var exp_digits := exp_text.trim_prefix("-") \
				.trim_prefix("+").lstrip("0")
			exp_val = 1000000000
			if exp_digits.length() <= 9:
				exp_val = exp_text.to_int()
			elif exp_text.begins_with("-"):
				exp_val = -1000000000
		var eff := point_at - first_sig - 1 + exp_val
		if eff > 308 or eff < -400:
			return {"ok": false, "value": 0.0}
		if t.length() > 40 or absi(exp_val) > 400:
			var sig := digits.substr(first_sig, 40)
			parse_text = ("-" if t.begins_with("-") else "") \
				+ sig[0] + ("." + sig.substr(1)
					if sig.length() > 1 else "") \
				+ "e" + str(eff)
	var f := parse_text.to_float()  # "1e999" parses to inf
	if not is_finite(f):
		return {"ok": false, "value": 0.0}
	if f == 0.0:
		var mantissa := body.to_lower().get_slice("e", 0)
		for ch in mantissa:
			if ch >= "1" and ch <= "9":
				return {"ok": false, "value": 0.0}  # underflowed to 0
	return {"ok": true, "value": f}  # to_float keeps -0.0's sign bit

## Float text that parses back to the exact same double. Decimal
## candidates are verified against Godot's (not correctly rounded)
## parser; when none round-trips — a few percent of doubles, most
## denormals — the exact hex form is used instead of silently
## changing the value in a CSV/JSON round-trip.
static func _float_text(v: float) -> String:
	if is_nan(v): return "nan"
	if is_inf(v): return "inf" if v > 0 else "-inf"
	if v == 0.0: return "-0.0" if 1.0 / v < 0.0 else "0.0"  # signf(-0.0) is 0 in Godot
	# Candidates are tried lazily, cheapest first: building all of
	# them up front (var_to_str, String.num, log/pow, three more
	# String.num) cost ~19 us per float even when str(v) — the
	# first candidate — already round-tripped, which is most
	# values. to_csv/value_to_text pay this per float cell.
	var cand := str(v)
	if cand.to_float() == v: return cand
	cand = var_to_str(v)
	if cand.to_float() == v: return cand
	cand = String.num(v, 17)
	if cand.to_float() == v: return cand
	# Scientific mantissa forms reach exponents String.num cannot
	# (its 17 is decimal places, so tiny/huge values print as 0.0 or
	# a 300-digit integer).
	var e := int(floor(log(absf(v)) / log(10.0)))
	var m := v / pow(10.0, float(e))
	if absf(m) >= 10.0: m /= 10.0; e += 1
	elif absf(m) < 1.0: m *= 10.0; e -= 1
	for prec in [16, 17, 15]:
		cand = String.num(m, prec) + "e" + str(e)
		if cand.to_float() == v: return cand
	return DatumText._hex_float_text(v)

## The container budget is shared across the whole expansion
## and counts shared-substructure revisits, not distinct
## containers : a DAG (25 arrays, each holding the
## last twice) otherwise expanded to 2^25 leaves in text/JSON
## and hung to_csv/to_json/stats labels, but counting every
## container silently truncated a legit 3,000-struct cell
## in CSV/JSON export past ~2,000 structs. Distinct
## containers are proportional to the input and spell out
## free; a container object met again spends the budget.
static func _text_state() -> Dictionary:
	return {"left": 4096, "visited": {}}

static func _text_gate(state: Dictionary, v: Variant) -> bool:
	if not (v is Array or v is Dictionary):
		return true
	if DatumValue._seen_before(state.visited, v):
		if int(state.left) <= 0:
			return false
		state.left = int(state.left) - 1
	return true

static func value_to_text(v: Variant) -> String:
	return _value_to_text(v, _text_state())

static func _value_to_text(v: Variant, budget: Dictionary) -> String:
	if not _text_gate(budget, v): return "<truncated>"
	if v is Array:  # JSON: exact for strings with , ; " spaces or empties
		var parts := []
		for item in v:
			if item is Color or item is Vector2 or item is Vector3:
				parts.append(json_stringify(_value_to_text(item, budget)))
			elif item is float and is_finite(item):
				# Hex float is not a JSON number; quote it so the array
				# text stays parseable and the element coerces back.
				var ft := _float_text(item)
				parts.append(json_stringify(ft) if ft.contains("0x") else ft)
			elif item is float:
				parts.append(json_stringify(str(item)))
			elif item is int and (item > 9007199254740991 or item < -9007199254740991):
				# A bare JSON number parses back as a double: past
				# 2^53 the element changed value (or overflowed to
				# 2^63 and the whole cell was refused on import).
				# Quote it; element coercion reads exact int text.
				parts.append(json_stringify(str(item)))
			elif item is StringName:
				parts.append(json_stringify(str(item)))
			elif item is Array or item is Dictionary \
					or DatumText._is_packed_array(item) or item is Object:
				# Nested/corrupt element: json_stringify(item)
				# printed an engine ERROR on a cyclic element and
				# bailed on a deep one; _json_value bounds both.
				parts.append(json_stringify(_json_value(item, 0, [], budget)))
			else:
				parts.append(json_stringify(item))
		return "[" + ",".join(parts) + "]"
	if DatumText._is_packed_array(v):
		# Same JSON array text as the equivalent Array (a packed
		# color/vector array would otherwise print "[(1, 0, 0, 1)]", which
		# no import path reads back).
		return _value_to_text(Array(v), budget)
	if v is Dictionary:
		return json_stringify(_json_value(v, 0, [], budget))
	if v is Color:
		# Hex is 8-bit per channel; only use it when it round-trips
		# exactly, otherwise keep full float precision as color(r,g,b,a)
		# (coerce parses both). HDR/negative components also land here.
		var hex: String = "#" + v.to_html(v.a < 1.0)
		if Color.html_is_valid(hex) and Color.html(hex) == v: return hex
		return "color(%s,%s,%s,%s)" % [_float_text(v.r), _float_text(v.g), _float_text(v.b), _float_text(v.a)]
	if v is Vector2: return "%s,%s" % [_float_text(v.x), _float_text(v.y)]
	if v is Vector3: return "%s,%s,%s" % [_float_text(v.x), _float_text(v.y), _float_text(v.z)]
	if v is bool: return "true" if v else "false"
	if v is float: return _float_text(v)
	if v is String: return v
	if v is StringName: return str(v)
	return DatumText._bounded_text(v) if v != null else ""

## JSON-safe form of a stored value. Cyclic/deep corrupt containers (only
## reachable by assigning rows/columns in code) would otherwise
## stack-overflow this recursion — a SCRIPT ERROR that would abort to_json()
## — so ancestors and depth are bounded and the placeholder text is what
## import then reports.
static func _json_value(v: Variant, depth: int = 0, ancestors: Array = [],
		budget: Dictionary = {}) -> Variant:
	if v is Color or v is Vector2 or v is Vector3: return value_to_text(v)
	if v is Array or v is Dictionary or DatumText._is_packed_array(v):
		for anc in ancestors:
			if is_same(v, anc): return "<circular>"
		if depth >= 128: return "<nested>"
		if budget.is_empty(): budget = _text_state()
		if not _text_gate(budget, v): return "<truncated>"
		ancestors.append(v)
		var out: Variant
		if v is Dictionary:
			# Unknown/corrupt dict cells ride along too: without
			# this, a nested NaN stringified to null with an
			# engine warning and a Color to "(1.0, 0.0, ...)"
			# text nothing reads back.
			out = {}
			var j_keys: Array = (v as Dictionary).keys()
			var j_vals: Array = (v as Dictionary).values()
			for i in j_keys.size():
				# By index: hashing a cyclic container key
				# prints a recursive_hash engine ERROR. Scalar
				# fast path as in to_json: identical results,
				# no recursive call per element.
				var jv = j_vals[i]
				out[j_keys[i] if j_keys[i] is String
					else DatumText._name_text(j_keys[i])] = jv \
					if jv == null or jv is String or jv is bool \
					or (jv is int and jv <= 9007199254740991 \
					and jv >= -9007199254740991) \
					else _json_value(jv, depth + 1, ancestors, budget)
		else:
			out = []
			for x in Array(v):
				out.append(x if x == null or x is String \
					or x is bool or (x is int \
					and x <= 9007199254740991 \
					and x >= -9007199254740991) \
					else _json_value(x, depth + 1, ancestors, budget))
		ancestors.remove_at(ancestors.size() - 1)
		return out
	if v is StringName: return str(v)
	if v is Resource: return v.resource_path
	if v is Object: return DatumText._bounded_text(v)
	if v is int and (v > 9007199254740991 or v < -9007199254740991):
		# JSON numbers parse back as double; past 2^53 an int64 would
		# change value (or overflow). Ride as exact text, like floats.
		return str(v)
	if v is float:
		# JSON.stringify keeps ~15 digits and turns NaN into null; ride
		# as exact text when the numeric form would change the value.
		# Import coerces it back (and refuses nan/inf with an issue).
		if not is_finite(v): return _float_text(v)
		if v == 0.0 and 1.0 / v < 0.0: return "-0.0"
		if JSON.stringify(v).to_float() != v: return _float_text(v)
	if v == null or v is String or v is bool or v is int or v is float:
		return v
	return DatumText._bounded_text(v)  # NodePath/RID/Callable…: no JSON form
