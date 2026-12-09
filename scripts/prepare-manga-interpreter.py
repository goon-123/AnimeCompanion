#!/usr/bin/env python3
"""Prepare the pinned interpreter plus our reviewable Dalvik semantics patch.

The generated checkout is build input, not an alternate extension engine or a
server. Never modify Cargo's shared dependency cache.
"""
import hashlib
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
REVISION = "38d3438d7e36b5c2c17414029fd36b2d717eefcb"
PATCH = ROOT / "Tools/MangaRuntime/support/dexvm-core.patch"
# 0.62.37: DEXVM_TRACE is read once, and the per-instruction debug logging
# (which formatted class names on every step) is gone: about 25% faster.
# 0.62.37: frames report their object ids, so a native that calls back into
# guest code many times (a sort) can reclaim what those calls left behind.
PATCHED_SOURCE_SHA256 = "c6fe3f3ec1e1c4a6e1a60e3008a637a02358b2a38cb81019b60b0ad34f1b3806"
BEFORE_YOUNG_SOURCE_SHA256 = "caf7ff2e0d34251a44e104a9597399d36da9cde8369beae9b63928885ba05c82"
PRE_TRACE_SOURCE_SHA256 = "164c68da9626a958e4b5ff67ac963f7d979a1e6300d611a2bd102ab9219c7255"
CLASS_ROOTS_SOURCE_SHA256 = "1dbf5fbcca0c37512a084fab5abc540ae7ad59207f689a7608720a4807eabc2f"
PATCHED_COLLECTIONS_SHA256 = "b738e83512704256bf7431c2286a8c4ab962f69b923209e55c55494831b916a4"
PRE_TRACE_COLLECTIONS_SHA256 = "6edb8d39fb82b09993b0b12da4315af2228e0cdd44f84b105a85265f5bffd040"
LEGACY_COLLECTIONS_SHA256 = "377a6ac4a1af671c067ebbcbfa25b7d7536d3e59a76792904544c9a7a33797e4"
PATCHED_JOIN_SHA256 = "2b867da9e5bf874102e6c755278e21e90801c34c9117eca2b5f783f446b7e068"
PRE_TRACE_JOIN_SHA256 = "dce8e171a42e6aa57fdda334f5eeec78f164515a3ed453d3bc8c5e6b0ade345f"
PATCHED_DECODER_SHA256 = "e4b078de9a7918e69ecc071eba0283a1e9e80855e36d752d439dcbf79809d30f"
PATCHED_STRING_SHA256 = "b07d4e38fd1d753f593e179aed9637e5657522a1fc6af1138adeabd2d373fca6"
# 0.62.27: GCM's initial counter for IVs that are not 12 bytes (emaqi).
PATCHED_CRYPTO_SHA256 = "bfbeab0e078554905c290ba6f46a4035cf28fb8a9d8cb2c35ebd6e73138b3e3c"
# 0.62.27: map keys decode through their key serializer (Map<Int, V>) and
# primitive list items and map values go in boxed.
# 0.62.37: list items decode one at a time and their scratch objects are
# reclaimed as the list goes.
PATCHED_SERIALIZATION_SHA256 = "1ff0de2bbfc6d1a21dab0d761841613fcf7e1847f1720b4e591b2919d3713de2"
BEFORE_WINDOW_SERIALIZATION_SHA256 = "ce259ddda110589a22ecf34a3fb773ac3b3f027301aab971879a6c20e44c63cd"
PRE_TRACE_SERIALIZATION_SHA256 = "bd2c9bde67e68a12dedd10169f9801cbc60db318af52388fbf498218be784de3"
# 0.62.38: a collection skips slots already free and drops dead payloads.
PATCHED_VM_SHA256 = "d4a0966743f115d2d30d6b747b8f0eb4ee6ac9ba045faf82441b6f9148cd8643"
# 0.62.37: YoungWindow, when a long native loop should collect.
BEFORE_SLOTS_VM_SHA256 = "8710c18ac15dd060032fe28405341f5c79614fa6cd5c7ffc9af8492971b0c90e"
BEFORE_WINDOW_VM_SHA256 = "234271349c0b0807550bba9f3e1af20737cce8be18184a8cd6b38bfa4237d211"
BEFORE_YOUNG_VM_SHA256 = "0da74ce2be64920dd195950e105bf3507e2595677e271d103f5598d4a36778b0"
# 0.62.38: a slot is listed as free once. Two collections in a row listed
# it twice, so two live objects later shared it (kept sources failed with
# impossible missing calls until retried).
PATCHED_OBJECT_SHA256 = "0665692ada7cbbe706d01de1cf3aabe5da86111f790548f2ed23e64f3637bfe3"
# 0.62.37: the arena lists its free slots for Vm::gc_young.
BEFORE_SLOTS_OBJECT_SHA256 = "b6d02e7486860b0460ce801e5846820b3c9e3f99994cbf53f77908c9d3fe7bf5"
PRE_TRACE_VM_SHA256 = "802f23b8e97489625ff001953bf56c3f808e2b03e8a196706590e4cd2889ccac"
# 0.62.26: a virtual call on null aborted the run or panicked the host.
NULL_FATAL_VM_SHA256 = "2df0ea39660b1b924aac9b8ba3851150fe595fc7a48312df0f242af64a526026"
NULL_FATAL_NATIVE_SHA256 = "eb671ffd6b30433d06b8892180cf767c90d634f63cf6058fdc6927970188dad7"
# 0.62.24: throw sites were cleared by every collection.
SITES_CLEARED_VM_SHA256 = "8e79d7a9929cde27ff3b32a05c9b3fcabf5117f1c46f3a68ea1dc66891c8419d"
CLASS_ROOTS_VM_SHA256 = "23437a0b6bd187c265664baf66b8a6ec698b9b88e8f21a4ec9d919fdc9f8618d"
# Throw sites for diagnostics: where an uncaught exception started.
PATCHED_SITES_SHA256 = {
    "src/keiyoushi.rs": "7b09c6511d1fab60c3e95f4a6953f775172ca4d21bd4679766906948b9329192",
    "src/vm/value.rs": "c90a40d0ab9bcdd0479e532bff62ca7f8b48c3bb049efb7c1831db946cfed4ac",
}
PRE_TRACE_SITES_SHA256 = {
    **PATCHED_SITES_SHA256,
    "src/keiyoushi.rs": "8265b15fec34a3279ad24eb443dad956ae53eb40788635d4325b16247d1559f2",
}
# Before 0.62.28 a fatal error (not an exception) did not record where it
# stopped the run.
PRE_FATAL_SOURCE_SHA256 = "99b1f6c374d9faddf2717314540a015c34b8c77fdfd24ce5da8268ca8675bca7"
PRE_FATAL_VM_SHA256 = "55475ecb00b62ce0c2f281e00a5e70bb79e04740fc1959bf80c5cd8a794e37c5"
PRE_FATAL_SITES_SHA256 = {
    **PRE_TRACE_SITES_SHA256,
    "src/keiyoushi.rs": "7bac6f339ef8e40a3b0610e9c8a7e3ac512db89b49342ee8f84c00515f2878e2",
}
PATCHED_HTTP_SHA256 = {
    "src/vm/native/mod.rs": "ebd45d7b45483785613db65f9fa0e6402d0c5358cecaf0448d707ac73bccdc69",
    "src/vm/native/keiyoushi.rs": "8f5eb2e21de678b74e08969b27ddb9a14d15d086d3c42a1981e01a3b9afdfb22",
    "src/vm/native/okhttp/mod.rs": "583f0eb431ffd1ddc989e2797d7c8ee95302ebfb278978479b14910223ae1151",
}
# 0.62.29 to 0.62.36, before DEXVM_TRACE was read once.
PRE_TRACE_HTTP_SHA256 = {
    "src/vm/native/mod.rs": "919540f7559723048d0bf78ac638efaf97436803b1687716d4722c2f09c6218f",
    "src/vm/native/keiyoushi.rs": "4996954d99fda5e2f4e189fddf27f6268d27d3469bf2f6e87fbb935137d92f58",
    # 0.62.29: HttpUrl path segments keep empty ones, as okhttp does.
    "src/vm/native/okhttp/mod.rs": "9cb784942bf01fdecac29a17a764ce94c3f1262dca21d125304d9706f1225620"
}
# Before 0.62.29 a root URL had no path segments (Comix).
PRE_SEGMENTS_HTTP_SHA256 = {
    **PRE_TRACE_HTTP_SHA256,
    "src/vm/native/okhttp/mod.rs": "d23d2d301d05d7744296b9708767cf3a633c4a72a46049e5520c59f3aff9dab2",
}
# Every generated checkout before 0.62.27 had the earlier native helpers.
LEGACY_HTTP_SHA256 = {**PRE_SEGMENTS_HTTP_SHA256, "src/vm/native/mod.rs": NULL_FATAL_NATIVE_SHA256}
DESTINATION = ROOT / "Tools/MangaRuntime/target/patched-dexvm"


def git(directory, *args):
    return subprocess.check_output(["git", "-C", str(directory), *args])


def verify(directory):
    if git(directory, "rev-parse", "HEAD").decode().strip() != REVISION:
        raise RuntimeError("Unexpected interpreter revision; leave existing files untouched")
    # Verify the entire tracked checkout, not only the patched function.
    changed = git(directory, "diff", "HEAD", "--name-only").decode().splitlines()
    if changed != ["src/dex/insn.rs","src/dex/read.rs","src/keiyoushi.rs","src/vm/crypto.rs","src/vm/interpret.rs","src/vm/mod.rs","src/vm/native/java/util/mod.rs","src/vm/native/keiyoushi.rs","src/vm/native/kotlin/collections.rs","src/vm/native/mod.rs","src/vm/native/okhttp/mod.rs","src/vm/native/serialization.rs","src/vm/object.rs","src/vm/value.rs"]:
        raise RuntimeError("Unexpected interpreter changes; leave existing files untouched")
    git(directory, "apply", "--reverse", "--check", str(PATCH))
    if hashlib.sha256((directory / "src/vm/mod.rs").read_bytes()).hexdigest() != PATCHED_VM_SHA256:
        raise RuntimeError("Unexpected VM class-root patch contents")
    if hashlib.sha256((directory / "src/vm/object.rs").read_bytes()).hexdigest() != PATCHED_OBJECT_SHA256:
        raise RuntimeError("Unexpected arena patch contents")
    if hashlib.sha256((directory / "src/vm/crypto.rs").read_bytes()).hexdigest() != PATCHED_CRYPTO_SHA256:
        raise RuntimeError("Unexpected GCM patch contents")
    if hashlib.sha256((directory / "src/vm/native/serialization.rs").read_bytes()).hexdigest() != PATCHED_SERIALIZATION_SHA256:
        raise RuntimeError("Unexpected serialization patch contents")
    digest = hashlib.sha256((directory / "src/vm/interpret.rs").read_bytes()).hexdigest()
    if digest != PATCHED_SOURCE_SHA256:
        raise RuntimeError("Unexpected interpreter patch contents")
    digest = hashlib.sha256((directory / "src/vm/native/java/util/mod.rs").read_bytes()).hexdigest()
    if digest != PATCHED_COLLECTIONS_SHA256:
        raise RuntimeError("Unexpected collection patch contents")
    digest = hashlib.sha256((directory / "src/vm/native/kotlin/collections.rs").read_bytes()).hexdigest()
    if digest != PATCHED_JOIN_SHA256:
        raise RuntimeError("Unexpected Kotlin collection patch contents")
    digest = hashlib.sha256((directory / "src/dex/insn.rs").read_bytes()).hexdigest()
    if digest != PATCHED_DECODER_SHA256:
        raise RuntimeError("Unexpected bytecode decoder patch contents")
    if hashlib.sha256((directory / "src/dex/read.rs").read_bytes()).hexdigest() != PATCHED_STRING_SHA256:
        raise RuntimeError("Unexpected modified UTF-8 decoder patch contents")
    for path, expected in PATCHED_HTTP_SHA256.items():
        if hashlib.sha256((directory / path).read_bytes()).hexdigest() != expected:
            raise RuntimeError("Unexpected request transport patch contents")
    for path, expected in PATCHED_SITES_SHA256.items():
        if hashlib.sha256((directory / path).read_bytes()).hexdigest() != expected:
            raise RuntimeError("Unexpected throw-site patch contents")
    if git(directory, "ls-files", "--others", "--exclude-standard").strip():
        raise RuntimeError("Unexpected files in interpreter checkout")


DESTINATION.parent.mkdir(parents=True, exist_ok=True)
if DESTINATION.exists():
    # CI may restore build 41's generated checkout via a cache prefix. Only
    # migrate that exact known state, and preserve it instead of resetting a
    # dirty directory. Unknown changes still stop verification unchanged.
    legacy = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines() == ["src/vm/interpret.rs"]
        and hashlib.sha256((DESTINATION / "src/vm/interpret.rs").read_bytes()).hexdigest()
            == "8227ecc575a7cfb085b5b908245389611d6937da33d7e371a5764bff3898482b"
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_full = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/kotlin/collections.rs"]
        and hashlib.sha256((DESTINATION / "src/vm/interpret.rs").read_bytes()).hexdigest() in {
            "5e867280ff79c12f4c79bce01ff1a677c50f2a842ebf4c6a04256c562321e05b",  # build 44
            "a9acb463bc1af9b0c65b86fccb075ac545fb9c4be5f39975c231340662afbb95",  # builds 45/46
        }
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": "657fb30464c446dd6f1ed218772abda7df484f76045ea5d00787d1f73f118a69",
                    "src/vm/native/java/util/mod.rs": LEGACY_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_current = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/kotlin/collections.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/vm/interpret.rs": "ed747088560a2451d8368502550832d4b69f85977bee70f15104dec2826a306c",
                    "src/vm/native/java/util/mod.rs": LEGACY_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_high_constants = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/vm/interpret.rs": "ed747088560a2451d8368502550832d4b69f85977bee70f15104dec2826a306c",  # builds 53/54
                    "src/vm/native/java/util/mod.rs": LEGACY_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_strings = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/vm/interpret.rs": "c22775d94d3adee9851f4c8335e874e201672df416be7f7315dc2c5f21f01ee3",  # build 57
                    "src/vm/native/java/util/mod.rs": LEGACY_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_fields = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": "c22775d94d3adee9851f4c8335e874e201672df416be7f7315dc2c5f21f01ee3",  # build 58
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_class_roots = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/vm/interpret.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": CLASS_ROOTS_SOURCE_SHA256,  # build 59
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.24: class roots in mod.rs, before throw sites.
    legacy_before_sites = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": CLASS_ROOTS_SOURCE_SHA256,
                    "src/vm/mod.rs": CLASS_ROOTS_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_sites_cleared = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": PRE_FATAL_SOURCE_SHA256,
                    "src/vm/mod.rs": SITES_CLEARED_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                    **PRE_FATAL_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    legacy_null_fatal = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": PRE_FATAL_SOURCE_SHA256,
                    "src/vm/mod.rs": NULL_FATAL_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **LEGACY_HTTP_SHA256,
                    **PRE_FATAL_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.27 before the GCM counter and map key fixes: every other file current.
    legacy_before_gcm = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/interpret.rs": PRE_FATAL_SOURCE_SHA256,
                    "src/vm/mod.rs": PRE_FATAL_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    **PRE_SEGMENTS_HTTP_SHA256,
                    **PRE_FATAL_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.27's checkout: every file current except the fatal-site recording.
    legacy_before_fatal_sites = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": PRE_FATAL_SOURCE_SHA256,
                    "src/vm/mod.rs": PRE_FATAL_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    "src/vm/native/serialization.rs": PRE_TRACE_SERIALIZATION_SHA256,
                    **PRE_SEGMENTS_HTTP_SHA256,
                    **PRE_FATAL_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.28's checkout: every file current except the path segments.
    legacy_before_path_segments = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": PRE_TRACE_SOURCE_SHA256,
                    "src/vm/mod.rs": PRE_TRACE_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    "src/vm/native/serialization.rs": PRE_TRACE_SERIALIZATION_SHA256,
                    **PRE_SEGMENTS_HTTP_SHA256,
                    **PRE_TRACE_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.29 to 0.62.36: every file current except the trace checks.
    legacy_before_trace_once = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": PRE_TRACE_SOURCE_SHA256,
                    "src/vm/mod.rs": PRE_TRACE_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PRE_TRACE_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PRE_TRACE_JOIN_SHA256,
                    "src/vm/native/serialization.rs": PRE_TRACE_SERIALIZATION_SHA256,
                    **PRE_TRACE_HTTP_SHA256,
                    **PRE_TRACE_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.37's first push: trace checks read once, before Vm::gc_young.
    legacy_before_young = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": BEFORE_YOUNG_SOURCE_SHA256,
                    "src/vm/mod.rs": BEFORE_YOUNG_VM_SHA256,
                    "src/vm/native/java/util/mod.rs": PATCHED_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PATCHED_JOIN_SHA256,
                    "src/vm/native/serialization.rs": BEFORE_WINDOW_SERIALIZATION_SHA256,
                    **PATCHED_HTTP_SHA256,
                    **PATCHED_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.37's second push: Vm::gc_young, before YoungWindow and list decoding.
    legacy_before_window = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/object.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": PATCHED_SOURCE_SHA256,
                    "src/vm/mod.rs": BEFORE_WINDOW_VM_SHA256,
                    "src/vm/object.rs": BEFORE_SLOTS_OBJECT_SHA256,
                    "src/vm/native/java/util/mod.rs": PATCHED_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PATCHED_JOIN_SHA256,
                    "src/vm/native/serialization.rs": BEFORE_WINDOW_SERIALIZATION_SHA256,
                    **PATCHED_HTTP_SHA256,
                    **PATCHED_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    # 0.62.37 as released.
    legacy_before_slots = (
        git(DESTINATION, "rev-parse", "HEAD").decode().strip() == REVISION
        and git(DESTINATION, "diff", "HEAD", "--name-only").decode().splitlines()
            == ["src/dex/insn.rs", "src/dex/read.rs", "src/keiyoushi.rs", "src/vm/crypto.rs", "src/vm/interpret.rs", "src/vm/mod.rs", "src/vm/native/java/util/mod.rs", "src/vm/native/keiyoushi.rs", "src/vm/native/kotlin/collections.rs", "src/vm/native/mod.rs", "src/vm/native/okhttp/mod.rs", "src/vm/native/serialization.rs", "src/vm/object.rs", "src/vm/value.rs"]
        and all(hashlib.sha256((DESTINATION / path).read_bytes()).hexdigest() == digest
                for path, digest in {
                    "src/dex/insn.rs": PATCHED_DECODER_SHA256,
                    "src/dex/read.rs": PATCHED_STRING_SHA256,
                    "src/vm/crypto.rs": PATCHED_CRYPTO_SHA256,
                    "src/vm/interpret.rs": PATCHED_SOURCE_SHA256,
                    "src/vm/mod.rs": BEFORE_SLOTS_VM_SHA256,
                    "src/vm/object.rs": BEFORE_SLOTS_OBJECT_SHA256,
                    "src/vm/native/java/util/mod.rs": PATCHED_COLLECTIONS_SHA256,
                    "src/vm/native/kotlin/collections.rs": PATCHED_JOIN_SHA256,
                    "src/vm/native/serialization.rs": PATCHED_SERIALIZATION_SHA256,
                    **PATCHED_HTTP_SHA256,
                    **PATCHED_SITES_SHA256,
                }.items())
        and not git(DESTINATION, "ls-files", "--others", "--exclude-standard").strip()
    )
    if legacy_before_slots or legacy_before_window or legacy_before_young or legacy_before_trace_once or legacy_before_path_segments or legacy_before_fatal_sites or legacy_before_gcm or legacy or legacy_full or legacy_current or legacy_high_constants or legacy_strings or legacy_fields or legacy_class_roots or legacy_before_sites or legacy_sites_cleared or legacy_null_fatal:
        backup = Path(tempfile.mkdtemp(prefix="manga-legacy-interpreter-", dir=DESTINATION.parent)) / "source"
        DESTINATION.rename(backup)
        print(f"Preserved the known previous generated interpreter at {backup}")
if not DESTINATION.exists():
    with tempfile.TemporaryDirectory(prefix="manga-interpreter-", dir=DESTINATION.parent) as temporary:
        directory = Path(temporary) / "source"
        directory.mkdir()
        git(directory, "init", "--quiet")
        try:
            git(directory, "fetch", "--quiet", "--depth=1", "https://github.com/tachibana-shin/dexvm", REVISION)
        except subprocess.CalledProcessError:
            print("Fetching the same pinned interpreter revision from the public fork", flush=True)
            git(directory, "fetch", "--quiet", "--depth=1", "https://github.com/Volkor3-16/dexvm", REVISION)
        git(directory, "checkout", "--quiet", "--detach", "FETCH_HEAD")
        git(directory, "apply", "--check", str(PATCH))
        git(directory, "apply", str(PATCH))
        verify(directory)
        directory.rename(DESTINATION)
verify(DESTINATION)
print(f"Interpreter {REVISION[:12]}, patch SHA-256 {hashlib.sha256(PATCH.read_bytes()).hexdigest()}")
