//! java.security and the javax.crypto pieces dexvm lacks, for sources that
//! exchange keys with their sites: RSA and NIST P-256 keys (KeyFactory,
//! KeyPairGenerator, X.509 and PKCS#8 encodings, EC parameter specs), ECDH
//! KeyAgreement, Signature (ECDSA and RSA PKCS#1 v1.5), the RSA Cipher
//! (PKCS#1 v1.5, OAEP and raw), AES-CTR, incremental Mac updates, and
//! BigInteger's sign-magnitude constructor and constants.
//!
//! A key's payload is its standard encoding: X.509 SubjectPublicKeyInfo for
//! public keys, PKCS#8 for private keys. `getEncoded()` is therefore exact,
//! and every operation re-parses validated DER. The RustCrypto crates do the
//! cryptography; this file only adapts the Java API, following Android's
//! provider where it differs from desktop Java ("RSA" is RSA/ECB/NoPadding,
//! OAEP's MGF1 digest defaults to the OAEP digest).
use dexvm::vm::{
    error::JvmError,
    object::{ArrayData, Native},
    NatErr, NativeEntry, NativeFn, Vm,
};
use dexvm::JValue;
use getrandom::SysRng;
use num_bigint::{BigInt, Sign};
use p256::ecdsa::signature::hazmat::{PrehashSigner as _, PrehashVerifier as _};
use p256::elliptic_curve::sec1::ToSec1Point as _;
use p256::elliptic_curve::Generate as _;
use rsa::pkcs8::{
    DecodePrivateKey as _, DecodePublicKey as _, EncodePrivateKey as _, EncodePublicKey as _,
};
use rsa::traits::PublicKeyParts as _;
use sha1::Sha1;
use sha2::{Digest as _, Sha224, Sha256, Sha384, Sha512};
use std::sync::OnceLock;
type R = Result<JValue, NatErr>;

const KEY: &str = "Ljava/security/Key;";
const PUBLIC_KEY: &str = "Ljava/security/PublicKey;";
const PRIVATE_KEY: &str = "Ljava/security/PrivateKey;";
const SECRET_KEY: &str = "Ljavax/crypto/SecretKey;";
const RSA_KEY: &str = "Ljava/security/interfaces/RSAKey;";
const RSA_PUBLIC_KEY: &str = "Ljava/security/interfaces/RSAPublicKey;";
const RSA_PRIVATE_KEY: &str = "Ljava/security/interfaces/RSAPrivateKey;";
const EC_KEY: &str = "Ljava/security/interfaces/ECKey;";
const EC_PUBLIC_KEY: &str = "Ljava/security/interfaces/ECPublicKey;";
const EC_PRIVATE_KEY: &str = "Ljava/security/interfaces/ECPrivateKey;";
// Android's provider class names, so getClass() reads as it does on a phone.
const RSA_PUBLIC: &str = "Lcom/android/org/conscrypt/OpenSSLRSAPublicKey;";
const RSA_PRIVATE: &str = "Lcom/android/org/conscrypt/OpenSSLRSAPrivateCrtKey;";
const EC_PUBLIC: &str = "Lcom/android/org/conscrypt/OpenSSLECPublicKey;";
const EC_PRIVATE: &str = "Lcom/android/org/conscrypt/OpenSSLECPrivateKey;";
const KEY_PAIR: &str = "Ljava/security/KeyPair;";
const KEY_FACTORY: &str = "Ljava/security/KeyFactory;";
const KEY_PAIR_GENERATOR: &str = "Ljava/security/KeyPairGenerator;";
const ALGORITHM_PARAMETERS: &str = "Ljava/security/AlgorithmParameters;";
const SIGNATURE: &str = "Ljava/security/Signature;";
const KEY_AGREEMENT: &str = "Ljavax/crypto/KeyAgreement;";
const X509_SPEC: &str = "Ljava/security/spec/X509EncodedKeySpec;";
const PKCS8_SPEC: &str = "Ljava/security/spec/PKCS8EncodedKeySpec;";
const RSA_PUBLIC_SPEC: &str = "Ljava/security/spec/RSAPublicKeySpec;";
const RSA_KEYGEN_SPEC: &str = "Ljava/security/spec/RSAKeyGenParameterSpec;";
const EC_GEN_SPEC: &str = "Ljava/security/spec/ECGenParameterSpec;";
const EC_PARAMETER_SPEC: &str = "Ljava/security/spec/ECParameterSpec;";
const EC_POINT: &str = "Ljava/security/spec/ECPoint;";
const EC_PUBLIC_SPEC: &str = "Ljava/security/spec/ECPublicKeySpec;";
const EC_PRIVATE_SPEC: &str = "Ljava/security/spec/ECPrivateKeySpec;";
const ELLIPTIC_CURVE: &str = "Ljava/security/spec/EllipticCurve;";
const EC_FIELD: &str = "Ljava/security/spec/ECField;";
const EC_FIELD_FP: &str = "Ljava/security/spec/ECFieldFp;";
const MGF1_SPEC: &str = "Ljava/security/spec/MGF1ParameterSpec;";
const OAEP_SPEC: &str = "Ljavax/crypto/spec/OAEPParameterSpec;";
const PSOURCE: &str = "Ljavax/crypto/spec/PSource;";
const PSPECIFIED: &str = "Ljavax/crypto/spec/PSource$PSpecified;";
const SECRET_KEY_SPEC: &str = "Ljavax/crypto/spec/SecretKeySpec;";
const CIPHER: &str = "Ljavax/crypto/Cipher;";
const MAC: &str = "Ljavax/crypto/Mac;";
const BIG_INTEGER: &str = "Ljava/math/BigInteger;";

const GENERAL_SECURITY: &str = "Ljava/security/GeneralSecurityException;";
const NO_SUCH_ALGORITHM: &str = "Ljava/security/NoSuchAlgorithmException;";
const KEY_EXCEPTION: &str = "Ljava/security/KeyException;";
const INVALID_KEY: &str = "Ljava/security/InvalidKeyException;";
const INVALID_KEY_SPEC: &str = "Ljava/security/spec/InvalidKeySpecException;";
const INVALID_PARAMETER_SPEC: &str = "Ljava/security/spec/InvalidParameterSpecException;";
const INVALID_ALGORITHM_PARAMETER: &str = "Ljava/security/InvalidAlgorithmParameterException;";
const INVALID_PARAMETER: &str = "Ljava/security/InvalidParameterException;";
const SIGNATURE_EXCEPTION: &str = "Ljava/security/SignatureException;";
const BAD_PADDING: &str = "Ljavax/crypto/BadPaddingException;";
const ILLEGAL_BLOCK_SIZE: &str = "Ljavax/crypto/IllegalBlockSizeException;";
const ILLEGAL_STATE: &str = "Ljava/lang/IllegalStateException;";
const NUMBER_FORMAT: &str = "Ljava/lang/NumberFormatException;";

/// Parents come first so each superclass exists when its child is linked.
const EXCEPTIONS: &[(&str, &str)] = &[
    (GENERAL_SECURITY, "Ljava/lang/Exception;"),
    (NO_SUCH_ALGORITHM, GENERAL_SECURITY),
    (KEY_EXCEPTION, GENERAL_SECURITY),
    (INVALID_KEY, KEY_EXCEPTION),
    (INVALID_KEY_SPEC, GENERAL_SECURITY),
    (INVALID_PARAMETER_SPEC, GENERAL_SECURITY),
    (INVALID_ALGORITHM_PARAMETER, GENERAL_SECURITY),
    (SIGNATURE_EXCEPTION, GENERAL_SECURITY),
    (BAD_PADDING, GENERAL_SECURITY),
    ("Ljavax/crypto/AEADBadTagException;", BAD_PADDING),
    (ILLEGAL_BLOCK_SIZE, GENERAL_SECURITY),
    (INVALID_PARAMETER, "Ljava/lang/IllegalArgumentException;"),
];

// NIST P-256 (secp256r1, prime256v1) domain parameters.
const P256_P: &str = "ffffffff00000001000000000000000000000000ffffffffffffffffffffffff";
const P256_A: &str = "ffffffff00000001000000000000000000000000fffffffffffffffffffffffc";
const P256_B: &str = "5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b";
const P256_GX: &str = "6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296";
const P256_GY: &str = "4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5";
const P256_N: &str = "ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551";
const P256_NAMES: &[&str] = &[
    "SECP256R1",
    "PRIME256V1",
    "P-256",
    "P256",
    "NIST P-256",
    "1.2.840.10045.3.1.7",
];

const ENCRYPT_MODE: i32 = 1;
const DECRYPT_MODE: i32 = 2;

fn charge(vm: &mut Vm, cost: i64) -> Result<(), NatErr> {
    if vm.budget <= cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

fn register(
    vm: &mut Vm,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    instance: bool,
    f: NativeFn,
) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class,
        name,
        sig,
        instance,
        f,
    })
}

fn existing(vm: &mut Vm, class: &str, name: &str, sig: &str) -> Option<NativeFn> {
    let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
    vm.natives.get(&key).copied()
}

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}

fn fail(vm: &mut Vm, class: &str, message: impl Into<String>) -> NatErr {
    NatErr::Throw(vm.throwable_of(class, message))
}

fn object(vm: &mut Vm, value: JValue) -> Result<u32, NatErr> {
    match value {
        JValue::Obj(id) => Ok(id),
        _ => Err(npe(vm)),
    }
}

fn text(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    vm.str_of_jvalue(value).ok_or_else(|| npe(vm))
}

fn bytes(vm: &mut Vm, value: JValue) -> Result<Vec<u8>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Array(ArrayData::Byte(data))) => {
            charge(vm, 1 + (data.len() / 4096) as i64)?;
            Ok(data.into_iter().map(|b| b as u8).collect())
        }
        _ => Err(npe(vm)),
    }
}

/// `array[offset, offset + length)`, or the exception Java throws.
fn byte_range(
    vm: &mut Vm,
    array: JValue,
    offset: JValue,
    length: JValue,
) -> Result<Vec<u8>, NatErr> {
    let data = bytes(vm, array)?;
    let (Ok(start), Ok(count)) = (
        usize::try_from(offset.as_int()),
        usize::try_from(length.as_int()),
    ) else {
        return Err(fail(
            vm,
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "negative offset or length",
        ));
    };
    match start
        .checked_add(count)
        .and_then(|end| data.get(start..end))
    {
        Some(slice) => Ok(slice.to_vec()),
        None => Err(fail(
            vm,
            "Ljava/lang/ArrayIndexOutOfBoundsException;",
            "range outside the array",
        )),
    }
}

fn byte_array(vm: &mut Vm, data: &[u8]) -> R {
    vm.alloc_native(
        "[B",
        Native::Array(ArrayData::Byte(data.iter().map(|b| *b as i8).collect())),
    )
    .map_err(NatErr::Fatal)
}

fn set_native(vm: &mut Vm, this: JValue, native: Native) -> R {
    let id = object(vm, this)?;
    vm.arena.objects[id as usize].native = Some(native);
    Ok(JValue::Null)
}

fn parts(vm: &mut Vm, value: JValue) -> Result<Vec<JValue>, NatErr> {
    match vm.payload_of(value) {
        Some(Native::List(values)) => Ok(values),
        _ => Err(npe(vm)),
    }
}

fn part(vm: &mut Vm, value: JValue, index: usize) -> R {
    parts(vm, value)?.get(index).copied().ok_or_else(|| npe(vm))
}

fn set_part(vm: &mut Vm, value: JValue, index: usize, item: JValue) -> Result<(), NatErr> {
    let id = object(vm, value)?;
    match vm.arena.objects[id as usize].native.as_mut() {
        Some(Native::List(values)) if index < values.len() => {
            values[index] = item;
            Ok(())
        }
        _ => Err(npe(vm)),
    }
}

fn list(vm: &mut Vm, class: &str, values: Vec<JValue>) -> R {
    vm.alloc_native(class, Native::List(values))
        .map_err(NatErr::Fatal)
}

fn big(vm: &mut Vm, value: JValue) -> Result<BigInt, NatErr> {
    match vm.payload_of(value) {
        Some(Native::BigInt(number)) => Ok(number),
        _ => Err(npe(vm)),
    }
}

fn big_object(vm: &mut Vm, number: BigInt) -> R {
    vm.alloc_native(BIG_INTEGER, Native::BigInt(number))
        .map_err(NatErr::Fatal)
}

fn hex(value: &str) -> BigInt {
    BigInt::parse_bytes(value.as_bytes(), 16).unwrap_or_default()
}

fn unsigned(number: &BigInt) -> Option<Vec<u8>> {
    match number.sign() {
        Sign::Minus => None,
        _ => Some(number.to_bytes_be().1),
    }
}

/// Big-endian `number`, left-padded to `width` bytes.
fn fixed_width(number: &BigInt, width: usize) -> Option<Vec<u8>> {
    let data = unsigned(number)?;
    let data = if data == [0] { Vec::new() } else { data };
    if data.len() > width {
        return None;
    }
    let mut out = vec![0; width - data.len()];
    out.extend_from_slice(&data);
    Some(out)
}

fn is(vm: &mut Vm, value: JValue, desc: &str) -> bool {
    let JValue::Obj(id) = value else { return false };
    let Ok(target) = vm.ensure_class_by_desc(desc) else {
        return false;
    };
    let class = vm.arena.objects[id as usize].class;
    vm.is_assignable(class, target).unwrap_or(false)
}

fn upper(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    Ok(text(vm, value)?.trim().to_ascii_uppercase())
}

// ---- keys ----

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Kind {
    RsaPublic,
    RsaPrivate,
    EcPublic,
    EcPrivate,
}

impl Kind {
    const ALL: [Kind; 4] = [
        Kind::RsaPublic,
        Kind::RsaPrivate,
        Kind::EcPublic,
        Kind::EcPrivate,
    ];
    fn class(self) -> &'static str {
        match self {
            Kind::RsaPublic => RSA_PUBLIC,
            Kind::RsaPrivate => RSA_PRIVATE,
            Kind::EcPublic => EC_PUBLIC,
            Kind::EcPrivate => EC_PRIVATE,
        }
    }
    fn algorithm(self) -> &'static str {
        match self {
            Kind::RsaPublic | Kind::RsaPrivate => "RSA",
            Kind::EcPublic | Kind::EcPrivate => "EC",
        }
    }
    fn public(self) -> bool {
        matches!(self, Kind::RsaPublic | Kind::EcPublic)
    }
    fn interfaces(self) -> [&'static str; 4] {
        match self {
            Kind::RsaPublic => [RSA_PUBLIC_KEY, RSA_KEY, PUBLIC_KEY, KEY],
            Kind::RsaPrivate => [RSA_PRIVATE_KEY, RSA_KEY, PRIVATE_KEY, KEY],
            Kind::EcPublic => [EC_PUBLIC_KEY, EC_KEY, PUBLIC_KEY, KEY],
            Kind::EcPrivate => [EC_PRIVATE_KEY, EC_KEY, PRIVATE_KEY, KEY],
        }
    }
}

fn kind_of(vm: &mut Vm, value: JValue) -> Option<(Kind, Vec<u8>)> {
    let JValue::Obj(id) = value else { return None };
    let class = vm.arena.objects[id as usize].class;
    for kind in Kind::ALL {
        if vm.ensure_class_by_desc(kind.class()).ok() == Some(class) {
            if let Some(Native::Key(der)) = vm.payload_of(value) {
                return Some((kind, der));
            }
        }
    }
    None
}

fn key_of(vm: &mut Vm, value: JValue) -> Result<(Kind, Vec<u8>), NatErr> {
    if value.is_null_ref() {
        return Err(fail(vm, INVALID_KEY, "key is null"));
    }
    kind_of(vm, value).ok_or_else(|| fail(vm, INVALID_KEY, "unsupported key type"))
}

fn key_object(vm: &mut Vm, kind: Kind, der: Vec<u8>) -> R {
    vm.alloc_native(kind.class(), Native::Key(der))
        .map_err(NatErr::Fatal)
}

fn rsa_public(der: &[u8]) -> Option<rsa::PublicKey> {
    rsa::PublicKey::from_public_key_der(der)
        .ok()
        .or_else(|| rsa::pkcs1::DecodeRsaPublicKey::from_pkcs1_der(der).ok())
}

fn rsa_private(der: &[u8]) -> Option<rsa::PrivateKey> {
    rsa::PrivateKey::from_pkcs8_der(der)
        .ok()
        .or_else(|| rsa::pkcs1::DecodeRsaPrivateKey::from_pkcs1_der(der).ok())
}

fn ec_public(der: &[u8]) -> Option<p256::PublicKey> {
    p256::PublicKey::from_public_key_der(der).ok()
}

fn ec_private(der: &[u8]) -> Option<p256::SecretKey> {
    p256::SecretKey::from_pkcs8_der(der)
        .ok()
        .or_else(|| p256::SecretKey::from_sec1_der(der).ok())
}

fn rsa_public_der(key: &rsa::PublicKey) -> Option<Vec<u8>> {
    key.to_public_key_der()
        .ok()
        .map(|document| document.as_bytes().to_vec())
}

fn rsa_private_der(key: &rsa::PrivateKey) -> Option<Vec<u8>> {
    key.to_pkcs8_der()
        .ok()
        .map(|document| document.as_bytes().to_vec())
}

fn ec_public_der(key: &p256::PublicKey) -> Option<Vec<u8>> {
    key.to_public_key_der()
        .ok()
        .map(|document| document.as_bytes().to_vec())
}

fn ec_private_der(key: &p256::SecretKey) -> Option<Vec<u8>> {
    key.to_pkcs8_der()
        .ok()
        .map(|document| document.as_bytes().to_vec())
}

fn rsa_public_of(vm: &mut Vm, der: &[u8]) -> Result<rsa::PublicKey, NatErr> {
    rsa_public(der).ok_or_else(|| fail(vm, INVALID_KEY, "malformed RSA public key"))
}

fn rsa_private_of(vm: &mut Vm, der: &[u8]) -> Result<rsa::PrivateKey, NatErr> {
    rsa_private(der).ok_or_else(|| fail(vm, INVALID_KEY, "malformed RSA private key"))
}

fn ec_public_of(vm: &mut Vm, der: &[u8]) -> Result<p256::PublicKey, NatErr> {
    ec_public(der).ok_or_else(|| fail(vm, INVALID_KEY, "malformed EC public key"))
}

fn ec_private_of(vm: &mut Vm, der: &[u8]) -> Result<p256::SecretKey, NatErr> {
    ec_private(der).ok_or_else(|| fail(vm, INVALID_KEY, "malformed EC private key"))
}

/// `Key.getEncoded()` for these keys and for SecretKeySpec.
fn key_encoded(vm: &mut Vm, args: &[JValue]) -> R {
    match vm.payload_of(args[0]) {
        Some(Native::Key(data)) => byte_array(vm, &data),
        _ => Ok(JValue::Null),
    }
}

fn key_algorithm(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, _) = key_of(vm, args[0])?;
    Ok(vm.alloc_string(kind.algorithm()))
}

fn key_format(vm: &mut Vm, args: &[JValue]) -> R {
    let format = match kind_of(vm, args[0]) {
        Some((kind, _)) if kind.public() => "X.509",
        Some(_) => "PKCS#8",
        None => "RAW",
    };
    Ok(vm.alloc_string(format))
}

fn key_hash(vm: &mut Vm, args: &[JValue]) -> R {
    let data = match vm.payload_of(args[0]) {
        Some(Native::Key(data)) => data,
        _ => Vec::new(),
    };
    Ok(JValue::Int(data.iter().fold(1i32, |hash, byte| {
        hash.wrapping_mul(31).wrapping_add(*byte as i8 as i32)
    })))
}

fn key_equals(vm: &mut Vm, args: &[JValue]) -> R {
    let left = kind_of(vm, args[0]);
    let right = kind_of(vm, args[1]);
    Ok(JValue::Int((left.is_some() && left == right) as i32))
}

fn rsa_modulus(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, der) = key_of(vm, args[0])?;
    let modulus = match kind {
        Kind::RsaPublic => rsa_public_of(vm, &der)?.n_bytes(),
        Kind::RsaPrivate => rsa_private_of(vm, &der)?.n_bytes(),
        _ => return Err(fail(vm, INVALID_KEY, "not an RSA key")),
    };
    big_object(vm, BigInt::from_bytes_be(Sign::Plus, &modulus))
}

fn rsa_public_exponent(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, der) = key_of(vm, args[0])?;
    let exponent = match kind {
        Kind::RsaPublic => rsa_public_of(vm, &der)?.e().to_be_bytes(),
        Kind::RsaPrivate => rsa_private_of(vm, &der)?.e().to_be_bytes(),
        _ => return Err(fail(vm, INVALID_KEY, "not an RSA key")),
    };
    big_object(vm, BigInt::from_bytes_be(Sign::Plus, &exponent))
}

fn rsa_private_exponent(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, der) = key_of(vm, args[0])?;
    if kind != Kind::RsaPrivate {
        return Err(fail(vm, INVALID_KEY, "not an RSA private key"));
    }
    let exponent = rsa::traits::PrivateKeyParts::d(&rsa_private_of(vm, &der)?).to_be_bytes();
    big_object(vm, BigInt::from_bytes_be(Sign::Plus, &exponent))
}

fn ec_w(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, der) = key_of(vm, args[0])?;
    let public = match kind {
        Kind::EcPublic => ec_public_of(vm, &der)?,
        Kind::EcPrivate => ec_private_of(vm, &der)?.public_key(),
        _ => return Err(fail(vm, INVALID_KEY, "not an EC key")),
    };
    point_of(vm, &public)
}

fn ec_s(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, der) = key_of(vm, args[0])?;
    if kind != Kind::EcPrivate {
        return Err(fail(vm, INVALID_KEY, "not an EC private key"));
    }
    let scalar = ec_private_of(vm, &der)?.to_bytes();
    big_object(vm, BigInt::from_bytes_be(Sign::Plus, &scalar))
}

fn ec_params(vm: &mut Vm, _args: &[JValue]) -> R {
    p256_parameters(vm)
}

fn point_of(vm: &mut Vm, public: &p256::PublicKey) -> R {
    let point = public.as_affine().to_sec1_point(false);
    let (Some(x), Some(y)) = (point.x(), point.y()) else {
        return Err(fail(vm, INVALID_KEY, "EC point at infinity"));
    };
    let x = big_object(vm, BigInt::from_bytes_be(Sign::Plus, x))?;
    let y = big_object(vm, BigInt::from_bytes_be(Sign::Plus, y))?;
    list(vm, EC_POINT, vec![x, y])
}

// ---- KeyPair ----

fn key_pair_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(vm, args[0], Native::List(vec![args[1], args[2]]))
}

fn key_pair_public(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 0)
}

fn key_pair_private(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 1)
}

// ---- encoded key specs ----

fn encoded_spec_init(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes(vm, args[1])?;
    set_native(vm, args[0], Native::Key(data))
}

fn x509_format(vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(vm.alloc_string("X.509"))
}

fn pkcs8_format(vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(vm.alloc_string("PKCS#8"))
}

fn encoded_spec_bytes(vm: &mut Vm, spec: JValue) -> Result<Vec<u8>, NatErr> {
    match vm.payload_of(spec) {
        Some(Native::Key(data)) => Ok(data),
        _ => Err(fail(vm, INVALID_KEY_SPEC, "encoded key spec has no bytes")),
    }
}

// ---- EC and RSA parameter specs ----

fn two_parts(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(vm, args[0], Native::List(vec![args[1], args[2]]))
}

fn one_part(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(vm, args[0], Native::List(vec![args[1]]))
}

fn first_part(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 0)
}

fn second_part(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 1)
}

fn third_part(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 2)
}

fn ec_parameter_spec_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(
        vm,
        args[0],
        Native::List(vec![
            args[1],
            args[2],
            args[3],
            JValue::Int(args[4].as_int()),
        ]),
    )
}

fn ec_parameter_spec_cofactor(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(part(vm, args[0], 3)?.as_int()))
}

fn elliptic_curve_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(vm, args[0], Native::List(vec![args[1], args[2], args[3]]))
}

fn field_size(vm: &mut Vm, args: &[JValue]) -> R {
    let p = part(vm, args[0], 0)?;
    Ok(JValue::Int(big(vm, p)?.bits() as i32))
}

fn rsa_keygen_spec_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(
        vm,
        args[0],
        Native::List(vec![JValue::Int(args[1].as_int()), args[2]]),
    )
}

fn rsa_keygen_spec_size(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(part(vm, args[0], 0)?.as_int()))
}

fn p256_parameters(vm: &mut Vm) -> R {
    let p = big_object(vm, hex(P256_P))?;
    let field = list(vm, EC_FIELD_FP, vec![p])?;
    let a = big_object(vm, hex(P256_A))?;
    let b = big_object(vm, hex(P256_B))?;
    let curve = list(vm, ELLIPTIC_CURVE, vec![field, a, b])?;
    let gx = big_object(vm, hex(P256_GX))?;
    let gy = big_object(vm, hex(P256_GY))?;
    let generator = list(vm, EC_POINT, vec![gx, gy])?;
    let order = big_object(vm, hex(P256_N))?;
    list(
        vm,
        EC_PARAMETER_SPEC,
        vec![curve, generator, order, JValue::Int(1)],
    )
}

/// A curve name, an ECGenParameterSpec or ECParameterSpec naming P-256.
fn names_p256(vm: &mut Vm, spec: JValue) -> Result<bool, NatErr> {
    if spec.is_null_ref() {
        return Ok(true);
    }
    if is(vm, spec, EC_GEN_SPEC) {
        let name = part(vm, spec, 0)?;
        let name = upper(vm, name)?;
        return Ok(P256_NAMES.contains(&name.as_str()));
    }
    if is(vm, spec, EC_PARAMETER_SPEC) {
        let curve = part(vm, spec, 0)?;
        let field = part(vm, curve, 0)?;
        let p = part(vm, field, 0)?;
        let a = part(vm, curve, 1)?;
        return Ok(big(vm, p)? == hex(P256_P) && big(vm, a)? == hex(P256_A));
    }
    Ok(false)
}

// ---- KeyFactory ----

fn factory_algorithm(vm: &mut Vm, name: JValue) -> Result<&'static str, NatErr> {
    let algorithm = upper(vm, name)?;
    match algorithm.as_str() {
        "RSA" => Ok("RSA"),
        "EC" | "ECDSA" | "ECDH" => Ok("EC"),
        _ => Err(fail(
            vm,
            NO_SUCH_ALGORITHM,
            format!("{algorithm} not available"),
        )),
    }
}

fn key_factory_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = factory_algorithm(vm, args[0])?;
    vm.alloc_native(KEY_FACTORY, Native::Key(algorithm.as_bytes().to_vec()))
        .map_err(NatErr::Fatal)
}

fn algorithm_of(vm: &mut Vm, this: JValue) -> Result<String, NatErr> {
    match vm.payload_of(this) {
        Some(Native::Key(name)) => Ok(String::from_utf8_lossy(&name).into_owned()),
        _ => Err(npe(vm)),
    }
}

fn key_factory_algorithm(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = algorithm_of(vm, args[0])?;
    Ok(vm.alloc_string(&algorithm))
}

fn key_factory_public(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 50)?;
    let algorithm = algorithm_of(vm, args[0])?;
    let spec = args[1];
    if spec.is_null_ref() {
        return Err(fail(vm, INVALID_KEY_SPEC, "key spec is null"));
    }
    let der = match algorithm.as_str() {
        "RSA" if is(vm, spec, X509_SPEC) => {
            let data = encoded_spec_bytes(vm, spec)?;
            rsa_public(&data).and_then(|key| rsa_public_der(&key))
        }
        "RSA" if is(vm, spec, RSA_PUBLIC_SPEC) => {
            let (n, e) = (part(vm, spec, 0)?, part(vm, spec, 1)?);
            let (n, e) = (big(vm, n)?, big(vm, e)?);
            rsa_from_parts(&n, &e).and_then(|key| rsa_public_der(&key))
        }
        "EC" if is(vm, spec, X509_SPEC) => {
            let data = encoded_spec_bytes(vm, spec)?;
            ec_public(&data).and_then(|key| ec_public_der(&key))
        }
        "EC" if is(vm, spec, EC_PUBLIC_SPEC) => {
            let params = part(vm, spec, 1)?;
            if !names_p256(vm, params)? {
                return Err(fail(
                    vm,
                    INVALID_KEY_SPEC,
                    "only the P-256 curve is supported",
                ));
            }
            let point = part(vm, spec, 0)?;
            let (x, y) = (part(vm, point, 0)?, part(vm, point, 1)?);
            let (x, y) = (big(vm, x)?, big(vm, y)?);
            let encoded = fixed_width(&x, 32)
                .zip(fixed_width(&y, 32))
                .map(|(x, y)| [&[4u8][..], &x, &y].concat());
            encoded
                .and_then(|data| p256::PublicKey::from_sec1_bytes(&data).ok())
                .and_then(|key| ec_public_der(&key))
        }
        _ => {
            return Err(fail(
                vm,
                INVALID_KEY_SPEC,
                format!("unsupported {algorithm} public key spec"),
            ))
        }
    };
    let kind = if algorithm == "RSA" {
        Kind::RsaPublic
    } else {
        Kind::EcPublic
    };
    match der {
        Some(der) => key_object(vm, kind, der),
        None => Err(fail(
            vm,
            INVALID_KEY_SPEC,
            format!("invalid {algorithm} public key"),
        )),
    }
}

fn rsa_from_parts(n: &BigInt, e: &BigInt) -> Option<rsa::PublicKey> {
    let (n, e) = (unsigned(n)?, unsigned(e)?);
    let n = rsa::BoxedUint::from_be_slice_vartime(&n);
    let e = rsa::BoxedUint::from_be_slice_vartime(&e);
    rsa::PublicKey::new(n, e).ok()
}

fn key_factory_private(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 50)?;
    let algorithm = algorithm_of(vm, args[0])?;
    let spec = args[1];
    if spec.is_null_ref() {
        return Err(fail(vm, INVALID_KEY_SPEC, "key spec is null"));
    }
    let der = match algorithm.as_str() {
        "RSA" if is(vm, spec, PKCS8_SPEC) => {
            let data = encoded_spec_bytes(vm, spec)?;
            rsa_private(&data).and_then(|key| rsa_private_der(&key))
        }
        "EC" if is(vm, spec, PKCS8_SPEC) => {
            let data = encoded_spec_bytes(vm, spec)?;
            ec_private(&data).and_then(|key| ec_private_der(&key))
        }
        "EC" if is(vm, spec, EC_PRIVATE_SPEC) => {
            let params = part(vm, spec, 1)?;
            if !names_p256(vm, params)? {
                return Err(fail(
                    vm,
                    INVALID_KEY_SPEC,
                    "only the P-256 curve is supported",
                ));
            }
            let s = part(vm, spec, 0)?;
            let s = big(vm, s)?;
            fixed_width(&s, 32)
                .and_then(|data| p256::SecretKey::from_slice(&data).ok())
                .and_then(|key| ec_private_der(&key))
        }
        _ => {
            return Err(fail(
                vm,
                INVALID_KEY_SPEC,
                format!("unsupported {algorithm} private key spec"),
            ))
        }
    };
    let kind = if algorithm == "RSA" {
        Kind::RsaPrivate
    } else {
        Kind::EcPrivate
    };
    match der {
        Some(der) => key_object(vm, kind, der),
        None => Err(fail(
            vm,
            INVALID_KEY_SPEC,
            format!("invalid {algorithm} private key"),
        )),
    }
}

// ---- KeyPairGenerator ----

fn generator_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = factory_algorithm(vm, args[0])?;
    let state = if algorithm == "RSA" {
        "RSA:2048"
    } else {
        "EC:256"
    };
    vm.alloc_native(KEY_PAIR_GENERATOR, Native::Key(state.as_bytes().to_vec()))
        .map_err(NatErr::Fatal)
}

fn generator_state(vm: &mut Vm, this: JValue) -> Result<(String, u32), NatErr> {
    let state = algorithm_of(vm, this)?;
    let (algorithm, size) = state.split_once(':').unwrap_or((state.as_str(), "0"));
    Ok((algorithm.to_string(), size.parse().unwrap_or(0)))
}

fn set_generator(vm: &mut Vm, this: JValue, algorithm: &str, size: u32) -> R {
    set_native(
        vm,
        this,
        Native::Key(format!("{algorithm}:{size}").into_bytes()),
    )
}

fn generator_size(vm: &mut Vm, args: &[JValue]) -> R {
    let (algorithm, _) = generator_state(vm, args[0])?;
    let size = args[1].as_int();
    let valid = match algorithm.as_str() {
        "RSA" => (512..=4096).contains(&size) && size % 8 == 0,
        _ => size == 256,
    };
    if !valid {
        return Err(fail(
            vm,
            INVALID_PARAMETER,
            format!("unsupported {algorithm} key size {size}"),
        ));
    }
    set_generator(vm, args[0], &algorithm, size as u32)
}

fn generator_spec(vm: &mut Vm, args: &[JValue]) -> R {
    let (algorithm, _) = generator_state(vm, args[0])?;
    let spec = args[1];
    match algorithm.as_str() {
        "EC" if !spec.is_null_ref() && names_p256(vm, spec)? => {
            set_generator(vm, args[0], "EC", 256)
        }
        "RSA" if is(vm, spec, RSA_KEYGEN_SPEC) => {
            let size = part(vm, spec, 0)?.as_int();
            let exponent = part(vm, spec, 1)?;
            let exponent = big(vm, exponent)?;
            if exponent != BigInt::from(65_537) || !(512..=4096).contains(&size) {
                return Err(fail(
                    vm,
                    INVALID_ALGORITHM_PARAMETER,
                    "only 512 to 4096 bit keys with exponent 65537 are supported",
                ));
            }
            set_generator(vm, args[0], "RSA", size as u32)
        }
        _ => Err(fail(
            vm,
            INVALID_ALGORITHM_PARAMETER,
            format!("unsupported {algorithm} key parameters"),
        )),
    }
}

fn generate_key_pair(vm: &mut Vm, args: &[JValue]) -> R {
    let (algorithm, size) = generator_state(vm, args[0])?;
    let (public, private) = if algorithm == "RSA" {
        charge(vm, i64::from(size) * 50)?;
        let private = rsa::PrivateKey::new(&mut SysRng, size as usize).map_err(|error| {
            fail(
                vm,
                INVALID_PARAMETER,
                format!("RSA key generation failed: {error}"),
            )
        })?;
        let public = private.to_public_key();
        let (Some(public), Some(private)) = (rsa_public_der(&public), rsa_private_der(&private))
        else {
            return Err(fail(vm, GENERAL_SECURITY, "RSA key encoding failed"));
        };
        (
            key_object(vm, Kind::RsaPublic, public)?,
            key_object(vm, Kind::RsaPrivate, private)?,
        )
    } else {
        charge(vm, 500)?;
        let secret = p256::SecretKey::try_generate_from_rng(&mut SysRng)
            .map_err(|_| fail(vm, GENERAL_SECURITY, "no system randomness"))?;
        let (Some(public), Some(private)) =
            (ec_public_der(&secret.public_key()), ec_private_der(&secret))
        else {
            return Err(fail(vm, GENERAL_SECURITY, "EC key encoding failed"));
        };
        (
            key_object(vm, Kind::EcPublic, public)?,
            key_object(vm, Kind::EcPrivate, private)?,
        )
    };
    list(vm, KEY_PAIR, vec![public, private])
}

// ---- AlgorithmParameters ----

fn parameters_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = upper(vm, args[0])?;
    if algorithm != "EC" {
        return Err(fail(
            vm,
            NO_SUCH_ALGORITHM,
            format!("{algorithm} AlgorithmParameters not available"),
        ));
    }
    let name = vm.alloc_string("EC");
    list(vm, ALGORITHM_PARAMETERS, vec![name, JValue::Null])
}

fn parameters_init(vm: &mut Vm, args: &[JValue]) -> R {
    let spec = args[1];
    let named = !spec.is_null_ref() && names_p256(vm, spec)?;
    if !named {
        return Err(fail(
            vm,
            INVALID_PARAMETER_SPEC,
            "only the P-256 curve is supported",
        ));
    }
    let parameters = if is(vm, spec, EC_PARAMETER_SPEC) {
        spec
    } else {
        p256_parameters(vm)?
    };
    set_part(vm, args[0], 1, parameters)?;
    Ok(JValue::Null)
}

fn parameters_spec(vm: &mut Vm, args: &[JValue]) -> R {
    let spec = part(vm, args[0], 1)?;
    if spec.is_null_ref() {
        return Err(fail(
            vm,
            INVALID_PARAMETER_SPEC,
            "AlgorithmParameters not initialized",
        ));
    }
    Ok(spec)
}

fn parameters_algorithm(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 0)
}

// ---- KeyAgreement (ECDH) ----

fn agreement_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = upper(vm, args[0])?;
    if algorithm != "ECDH" {
        return Err(fail(
            vm,
            NO_SUCH_ALGORITHM,
            format!("{algorithm} KeyAgreement not available"),
        ));
    }
    list(vm, KEY_AGREEMENT, vec![JValue::Null, JValue::Null])
}

fn agreement_init(vm: &mut Vm, args: &[JValue]) -> R {
    let (kind, _) = key_of(vm, args[1])?;
    if kind != Kind::EcPrivate {
        return Err(fail(vm, INVALID_KEY, "ECDH needs an EC private key"));
    }
    set_part(vm, args[0], 0, args[1])?;
    set_part(vm, args[0], 1, JValue::Null)?;
    Ok(JValue::Null)
}

fn agreement_phase(vm: &mut Vm, args: &[JValue]) -> R {
    charge(vm, 500)?;
    let private = part(vm, args[0], 0)?;
    if private.is_null_ref() {
        return Err(fail(vm, ILLEGAL_STATE, "KeyAgreement not initialized"));
    }
    if args[2].as_int() == 0 {
        return Err(fail(
            vm,
            ILLEGAL_STATE,
            "only single phase agreement is supported",
        ));
    }
    let (_, private) = key_of(vm, private)?;
    let (kind, public) = key_of(vm, args[1])?;
    if kind != Kind::EcPublic {
        return Err(fail(vm, INVALID_KEY, "ECDH needs an EC public key"));
    }
    let secret = ec_private_of(vm, &private)?;
    let public = ec_public_of(vm, &public)?;
    let shared = secret.diffie_hellman(&public);
    let array = byte_array(vm, shared.raw_secret_bytes())?;
    set_part(vm, args[0], 1, array)?;
    Ok(JValue::Null)
}

fn agreement_secret_bytes(vm: &mut Vm, this: JValue) -> Result<Vec<u8>, NatErr> {
    let secret = part(vm, this, 1)?;
    if secret.is_null_ref() {
        return Err(fail(vm, ILLEGAL_STATE, "key agreement has not completed"));
    }
    set_part(vm, this, 1, JValue::Null)?;
    bytes(vm, secret)
}

fn agreement_secret(vm: &mut Vm, args: &[JValue]) -> R {
    let secret = agreement_secret_bytes(vm, args[0])?;
    byte_array(vm, &secret)
}

fn agreement_secret_key(vm: &mut Vm, args: &[JValue]) -> R {
    let secret = agreement_secret_bytes(vm, args[0])?;
    vm.alloc_native(SECRET_KEY_SPEC, Native::Key(secret))
        .map_err(NatErr::Fatal)
}

// ---- Signature ----

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Hash {
    None,
    Sha1,
    Sha224,
    Sha256,
    Sha384,
    Sha512,
}

impl Hash {
    fn parse(name: &str) -> Option<Hash> {
        match name.replace('-', "").as_str() {
            "NONE" => Some(Hash::None),
            "SHA1" | "SHA" => Some(Hash::Sha1),
            "SHA224" => Some(Hash::Sha224),
            "SHA256" => Some(Hash::Sha256),
            "SHA384" => Some(Hash::Sha384),
            "SHA512" => Some(Hash::Sha512),
            _ => None,
        }
    }
    fn digest(self, data: &[u8]) -> Vec<u8> {
        match self {
            Hash::None => data.to_vec(),
            Hash::Sha1 => Sha1::digest(data).to_vec(),
            Hash::Sha224 => Sha224::digest(data).to_vec(),
            Hash::Sha256 => Sha256::digest(data).to_vec(),
            Hash::Sha384 => Sha384::digest(data).to_vec(),
            Hash::Sha512 => Sha512::digest(data).to_vec(),
        }
    }
}

struct SignatureAlgorithm {
    hash: Hash,
    rsa: bool,
    /// IEEE P1363 r‖s instead of DER, for ECDSA.
    raw: bool,
}

fn signature_algorithm(name: &str) -> Option<SignatureAlgorithm> {
    let name = name.to_ascii_uppercase();
    let (name, raw) = match name.strip_suffix("INP1363FORMAT") {
        Some(base) => (base.to_string(), true),
        None => (name, false),
    };
    let (hash, family) = name.split_once("WITH")?;
    let hash = Hash::parse(hash)?;
    match family {
        "ECDSA" => Some(SignatureAlgorithm {
            hash,
            rsa: false,
            raw,
        }),
        "RSA" if hash != Hash::None && !raw => Some(SignatureAlgorithm {
            hash,
            rsa: true,
            raw,
        }),
        _ => None,
    }
}

const SIGN: i32 = 1;
const VERIFY: i32 = 2;

fn signature_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let name = text(vm, args[0])?;
    if signature_algorithm(name.trim()).is_none() {
        return Err(fail(
            vm,
            NO_SUCH_ALGORITHM,
            format!("{name} Signature not available"),
        ));
    }
    let name = vm.alloc_string(name.trim());
    let data = byte_array(vm, &[])?;
    list(
        vm,
        SIGNATURE,
        vec![name, JValue::Null, data, JValue::Int(0)],
    )
}

fn signature_name(vm: &mut Vm, this: JValue) -> Result<(String, SignatureAlgorithm), NatErr> {
    let name = part(vm, this, 0)?;
    let name = text(vm, name)?;
    let algorithm = signature_algorithm(&name).ok_or_else(|| npe(vm))?;
    Ok((name, algorithm))
}

fn signature_init(vm: &mut Vm, this: JValue, key: JValue, mode: i32) -> R {
    let (_, algorithm) = signature_name(vm, this)?;
    let (kind, _) = key_of(vm, key)?;
    let expected = match (algorithm.rsa, mode) {
        (true, SIGN) => Kind::RsaPrivate,
        (true, _) => Kind::RsaPublic,
        (false, SIGN) => Kind::EcPrivate,
        (false, _) => Kind::EcPublic,
    };
    if kind != expected {
        return Err(fail(
            vm,
            INVALID_KEY,
            format!("{kind:?} key cannot be used here"),
        ));
    }
    let data = byte_array(vm, &[])?;
    set_part(vm, this, 1, key)?;
    set_part(vm, this, 2, data)?;
    set_part(vm, this, 3, JValue::Int(mode))?;
    Ok(JValue::Null)
}

fn signature_init_sign(vm: &mut Vm, args: &[JValue]) -> R {
    signature_init(vm, args[0], args[1], SIGN)
}

fn signature_init_verify(vm: &mut Vm, args: &[JValue]) -> R {
    signature_init(vm, args[0], args[1], VERIFY)
}

fn signature_append(vm: &mut Vm, this: JValue, more: &[u8]) -> R {
    if part(vm, this, 3)?.as_int() == 0 {
        return Err(fail(
            vm,
            SIGNATURE_EXCEPTION,
            "object not initialized for signature or verification",
        ));
    }
    let current = part(vm, this, 2)?;
    let mut data = bytes(vm, current)?;
    if data.len() + more.len() > 64 * 1024 * 1024 {
        return Err(fail(vm, SIGNATURE_EXCEPTION, "signature input too large"));
    }
    data.extend_from_slice(more);
    let array = byte_array(vm, &data)?;
    set_part(vm, this, 2, array)?;
    Ok(JValue::Null)
}

fn signature_update_byte(vm: &mut Vm, args: &[JValue]) -> R {
    signature_append(vm, args[0], &[args[1].as_int() as u8])
}

fn signature_update(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes(vm, args[1])?;
    signature_append(vm, args[0], &data)
}

fn signature_update_range(vm: &mut Vm, args: &[JValue]) -> R {
    let data = byte_range(vm, args[1], args[2], args[3])?;
    signature_append(vm, args[0], &data)
}

/// The accumulated input and key, after checking the mode; resets the input.
fn signature_take(
    vm: &mut Vm,
    this: JValue,
    mode: i32,
) -> Result<(SignatureAlgorithm, Vec<u8>, Vec<u8>), NatErr> {
    if part(vm, this, 3)?.as_int() != mode {
        let message = if mode == SIGN {
            "object not initialized for signing"
        } else {
            "object not initialized for verification"
        };
        return Err(fail(vm, SIGNATURE_EXCEPTION, message));
    }
    let (_, algorithm) = signature_name(vm, this)?;
    let key = part(vm, this, 1)?;
    let (_, der) = key_of(vm, key)?;
    let current = part(vm, this, 2)?;
    let data = bytes(vm, current)?;
    let empty = byte_array(vm, &[])?;
    set_part(vm, this, 2, empty)?;
    charge(vm, 500 + (data.len() / 1024) as i64)?;
    Ok((algorithm, der, data))
}

fn rsa_signature_scheme(hash: Hash) -> Option<rsa::Pkcs1v15Sign> {
    match hash {
        Hash::Sha1 => Some(rsa::Pkcs1v15Sign::new::<Sha1>()),
        Hash::Sha224 => Some(rsa::Pkcs1v15Sign::new::<Sha224>()),
        Hash::Sha256 => Some(rsa::Pkcs1v15Sign::new::<Sha256>()),
        Hash::Sha384 => Some(rsa::Pkcs1v15Sign::new::<Sha384>()),
        Hash::Sha512 => Some(rsa::Pkcs1v15Sign::new::<Sha512>()),
        Hash::None => None,
    }
}

fn signature_sign(vm: &mut Vm, args: &[JValue]) -> R {
    let (algorithm, der, data) = signature_take(vm, args[0], SIGN)?;
    let digest = algorithm.hash.digest(&data);
    let signature = if algorithm.rsa {
        let key = rsa_private_of(vm, &der)?;
        let scheme = rsa_signature_scheme(algorithm.hash)
            .ok_or_else(|| fail(vm, SIGNATURE_EXCEPTION, "unsupported digest"))?;
        key.sign(scheme, &digest)
            .map_err(|error| fail(vm, SIGNATURE_EXCEPTION, error.to_string()))?
    } else {
        let key = ec_private_of(vm, &der)?;
        let signer = p256::ecdsa::SigningKey::from(&key);
        let signature: p256::ecdsa::Signature = signer
            .sign_prehash(&digest)
            .map_err(|error| fail(vm, SIGNATURE_EXCEPTION, error.to_string()))?;
        if algorithm.raw {
            signature.to_bytes().to_vec()
        } else {
            signature.to_der().to_bytes().to_vec()
        }
    };
    byte_array(vm, &signature)
}

fn signature_verify(vm: &mut Vm, args: &[JValue]) -> R {
    let given = bytes(vm, args[1])?;
    let (algorithm, der, data) = signature_take(vm, args[0], VERIFY)?;
    let digest = algorithm.hash.digest(&data);
    let valid = if algorithm.rsa {
        let key = rsa_public_of(vm, &der)?;
        let scheme = rsa_signature_scheme(algorithm.hash)
            .ok_or_else(|| fail(vm, SIGNATURE_EXCEPTION, "unsupported digest"))?;
        key.verify(scheme, &digest, &given).is_ok()
    } else {
        let key = ec_public_of(vm, &der)?;
        let parsed = if algorithm.raw {
            p256::ecdsa::Signature::from_slice(&given)
        } else {
            p256::ecdsa::Signature::from_der(&given)
        };
        let Ok(signature) = parsed else {
            return Err(fail(vm, SIGNATURE_EXCEPTION, "malformed signature"));
        };
        p256::ecdsa::VerifyingKey::from(&key)
            .verify_prehash(&digest, &signature)
            .is_ok()
    };
    Ok(JValue::Int(valid as i32))
}

fn signature_algorithm_name(vm: &mut Vm, args: &[JValue]) -> R {
    part(vm, args[0], 0)
}

// ---- OAEP parameters ----

fn mgf1_init(vm: &mut Vm, args: &[JValue]) -> R {
    let name = text(vm, args[1])?;
    let name = vm.alloc_string(&name);
    set_native(vm, args[0], Native::List(vec![name]))
}

fn oaep_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_native(
        vm,
        args[0],
        Native::List(vec![args[1], args[2], args[3], args[4]]),
    )
}

fn pspecified_init(vm: &mut Vm, args: &[JValue]) -> R {
    let label = bytes(vm, args[1])?;
    set_native(vm, args[0], Native::Key(label))
}

fn pspecified_value(vm: &mut Vm, args: &[JValue]) -> R {
    key_encoded(vm, args)
}

fn psource_name(vm: &mut Vm, _args: &[JValue]) -> R {
    Ok(vm.alloc_string("PSpecified"))
}

fn install_oaep_constants(vm: &mut Vm) -> Result<(), JvmError> {
    let mut mgf = Vec::new();
    for (field, digest) in [
        ("SHA1", "SHA-1"),
        ("SHA224", "SHA-224"),
        ("SHA256", "SHA-256"),
        ("SHA384", "SHA-384"),
        ("SHA512", "SHA-512"),
    ] {
        let name = vm.alloc_string(digest);
        let spec = vm.alloc_native(MGF1_SPEC, Native::List(vec![name]))?;
        super::multipart_compat::static_value(vm, MGF1_SPEC, field, MGF1_SPEC, spec)?;
        mgf.push(spec);
    }
    let default = vm.alloc_native(PSPECIFIED, Native::Key(Vec::new()))?;
    super::multipart_compat::static_value(vm, PSPECIFIED, "DEFAULT", PSPECIFIED, default)?;
    let (sha1, mgf1) = (vm.alloc_string("SHA-1"), vm.alloc_string("MGF1"));
    let oaep = vm.alloc_native(OAEP_SPEC, Native::List(vec![sha1, mgf1, mgf[0], default]))?;
    super::multipart_compat::static_value(vm, OAEP_SPEC, "DEFAULT", OAEP_SPEC, oaep)?;
    Ok(())
}

// ---- Cipher: RSA and AES-CTR ----

static CIPHER_INSTANCE: OnceLock<NativeFn> = OnceLock::new();
static CIPHER_INIT_KEY: OnceLock<NativeFn> = OnceLock::new();
static CIPHER_INIT_SPEC: OnceLock<NativeFn> = OnceLock::new();
static CIPHER_FINAL_RANGE: OnceLock<NativeFn> = OnceLock::new();

const CTR: &str = "AES/CTR/NOPADDING";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Padding {
    None,
    Pkcs1,
    Oaep(Hash),
}

fn rsa_transformation(name: &str) -> Option<(String, Padding)> {
    let name = name.to_ascii_uppercase().replace("/NONE/", "/ECB/");
    let padding = match name.as_str() {
        // Android's provider: "RSA" alone is raw RSA without padding.
        "RSA" | "RSA/ECB/NOPADDING" => Padding::None,
        "RSA/ECB/PKCS1PADDING" => Padding::Pkcs1,
        "RSA/ECB/OAEPPADDING" => Padding::Oaep(Hash::Sha1),
        _ => {
            let digest = name
                .strip_prefix("RSA/ECB/OAEPWITH")?
                .strip_suffix("ANDMGF1PADDING")?;
            match Hash::parse(digest)? {
                Hash::None => return None,
                hash => Padding::Oaep(hash),
            }
        }
    };
    let canonical = match padding {
        Padding::None => "RSA/ECB/NOPADDING".to_string(),
        Padding::Pkcs1 => "RSA/ECB/PKCS1PADDING".to_string(),
        Padding::Oaep(_) => name,
    };
    Some((canonical, padding))
}

fn hash_code(hash: Hash) -> u8 {
    match hash {
        Hash::None => 0,
        Hash::Sha1 => 1,
        Hash::Sha224 => 2,
        Hash::Sha256 => 3,
        Hash::Sha384 => 4,
        Hash::Sha512 => 5,
    }
}

fn hash_from_code(code: u8) -> Hash {
    match code {
        1 => Hash::Sha1,
        2 => Hash::Sha224,
        3 => Hash::Sha256,
        4 => Hash::Sha384,
        5 => Hash::Sha512,
        _ => Hash::None,
    }
}

fn cipher_transformation(vm: &Vm, this: JValue) -> Option<String> {
    match vm.payload_of(this) {
        Some(Native::CipherState { transformation, .. }) => Some(transformation),
        _ => None,
    }
}

fn cipher_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let name = text(vm, args[0])?;
    let upper = name.trim().to_ascii_uppercase().replace("/NONE/", "/ECB/");
    let transformation = if upper == CTR {
        Some(CTR.to_string())
    } else if zero_padded(&upper) {
        Some(upper)
    } else if upper.starts_with("RSA") {
        match rsa_transformation(&upper) {
            Some((canonical, _)) => Some(canonical),
            None => {
                return Err(fail(
                    vm,
                    NO_SUCH_ALGORITHM,
                    format!("Cannot find any provider supporting {name}"),
                ))
            }
        }
    } else {
        None
    };
    match transformation {
        Some(transformation) => vm
            .alloc_native(
                CIPHER,
                Native::CipherState {
                    transformation,
                    mode: 0,
                    key: Vec::new(),
                    iv: Vec::new(),
                    tag_bits: 0,
                    aad: Vec::new(),
                },
            )
            .map_err(NatErr::Fatal),
        None => match CIPHER_INSTANCE.get() {
            Some(original) => original(vm, &[args[0]]),
            None => Err(fail(
                vm,
                NO_SUCH_ALGORITHM,
                format!("Cannot find any provider supporting {name}"),
            )),
        },
    }
}

fn cipher_instance_provider(vm: &mut Vm, args: &[JValue]) -> R {
    cipher_instance(vm, &[args[0]])
}

/// Digest and MGF1 digest for OAEP, from an OAEPParameterSpec or the
/// transformation's default (Android uses the OAEP digest for MGF1 too).
fn oaep_parameters(
    vm: &mut Vm,
    default: Hash,
    spec: JValue,
) -> Result<(Hash, Hash, Vec<u8>), NatErr> {
    if spec.is_null_ref() || !is(vm, spec, OAEP_SPEC) {
        if !spec.is_null_ref() {
            return Err(fail(
                vm,
                INVALID_ALGORITHM_PARAMETER,
                "OAEP needs an OAEPParameterSpec",
            ));
        }
        return Ok((default, default, Vec::new()));
    }
    let values = parts(vm, spec)?;
    let digest = upper(vm, values[0])?;
    let digest = Hash::parse(&digest).filter(|hash| *hash != Hash::None);
    let mgf_digest = if values[2].is_null_ref() {
        digest
    } else {
        let name = part(vm, values[2], 0)?;
        let name = upper(vm, name)?;
        Hash::parse(&name).filter(|hash| *hash != Hash::None)
    };
    let label = match vm.payload_of(values[3]) {
        Some(Native::Key(label)) => label,
        _ => Vec::new(),
    };
    match (digest, mgf_digest) {
        (Some(digest), Some(mgf)) => Ok((digest, mgf, label)),
        _ => Err(fail(
            vm,
            INVALID_ALGORITHM_PARAMETER,
            "unsupported OAEP digest",
        )),
    }
}

fn rsa_init(vm: &mut Vm, this: JValue, mode: i32, key: JValue, spec: JValue) -> R {
    let transformation = cipher_transformation(vm, this).ok_or_else(|| npe(vm))?;
    let (_, padding) = rsa_transformation(&transformation).ok_or_else(|| npe(vm))?;
    let (kind, der) = key_of(vm, key)?;
    if !matches!(kind, Kind::RsaPublic | Kind::RsaPrivate) {
        return Err(fail(vm, INVALID_KEY, "RSA cipher needs an RSA key"));
    }
    let mode = match mode {
        3 => ENCRYPT_MODE,
        4 => DECRYPT_MODE,
        mode => mode,
    };
    if mode != ENCRYPT_MODE && mode != DECRYPT_MODE {
        return Err(fail(
            vm,
            INVALID_PARAMETER,
            format!("unsupported cipher mode {mode}"),
        ));
    }
    let (digest, mgf, label) = match padding {
        Padding::Oaep(default) => {
            if !kind.public() && mode == ENCRYPT_MODE || kind.public() && mode == DECRYPT_MODE {
                return Err(fail(
                    vm,
                    INVALID_KEY,
                    "OAEP encrypts with a public key and decrypts with a private key",
                ));
            }
            oaep_parameters(vm, default, spec)?
        }
        _ => (Hash::None, Hash::None, Vec::new()),
    };
    let id = object(vm, this)?;
    if let Some(Native::CipherState {
        mode: stored_mode,
        key,
        iv,
        aad,
        tag_bits,
        ..
    }) = vm.arena.objects[id as usize].native.as_mut()
    {
        *stored_mode = mode as u8;
        *key = der;
        *iv = vec![kind.public() as u8, hash_code(digest), hash_code(mgf)];
        *aad = label;
        *tag_bits = 0;
    }
    Ok(JValue::Null)
}

fn cipher_init_key(vm: &mut Vm, args: &[JValue]) -> R {
    match cipher_transformation(vm, args[0]) {
        Some(t) if t.starts_with("RSA") => {
            rsa_init(vm, args[0], args[1].as_int(), args[2], JValue::Null)
        }
        _ => match CIPHER_INIT_KEY.get() {
            Some(original) => original(vm, args),
            None => Err(npe(vm)),
        },
    }
}

fn cipher_init_spec(vm: &mut Vm, args: &[JValue]) -> R {
    match cipher_transformation(vm, args[0]) {
        Some(t) if t.starts_with("RSA") => {
            rsa_init(vm, args[0], args[1].as_int(), args[2], args[3])
        }
        // `init(mode, key, null)`, as Keiyoushi's aesEcb() calls it: no
        // parameters, the same as `init(mode, key)`.
        _ if matches!(args[3], JValue::Null) => cipher_init_key(vm, &args[..3]),
        _ => match CIPHER_INIT_SPEC.get() {
            Some(original) => original(vm, args),
            None => Err(npe(vm)),
        },
    }
}

/// `init(mode, key, SecureRandom)`: the host's randomness is used instead.
fn cipher_init_random(vm: &mut Vm, args: &[JValue]) -> R {
    cipher_init_key(vm, &args[..3])
}

fn cipher_final_range(vm: &mut Vm, args: &[JValue]) -> R {
    let state = vm.payload_of(args[0]);
    let Some(Native::CipherState {
        transformation,
        mode,
        key,
        iv,
        aad,
        ..
    }) = state
    else {
        return Err(npe(vm));
    };
    if transformation.starts_with("RSA") || transformation == CTR {
        let input = byte_range(vm, args[1], args[2], args[3])?;
        charge(vm, 100 + (input.len() / 1024) as i64)?;
        let output = if transformation == CTR {
            aes_ctr(&key, &iv, &input).map_err(|message| fail(vm, INVALID_KEY, message))?
        } else {
            rsa_final(vm, &transformation, mode as i32, &key, &iv, &aad, &input)?
        };
        return byte_array(vm, &output);
    }
    if zero_padded(&transformation) {
        return zero_padded_final(vm, args, &transformation, mode);
    }
    match CIPHER_FINAL_RANGE.get() {
        Some(original) => original(vm, args),
        None => Err(npe(vm)),
    }
}

/// BouncyCastle's ZeroBytePadding, which Android offers for AES
/// ("AES/CBC/ZeroBytePadding", Mangago).
fn zero_padded(transformation: &str) -> bool {
    matches!(
        transformation,
        "AES/CBC/ZEROBYTEPADDING" | "AES/ECB/ZEROBYTEPADDING"
    )
}

/// Runs the unpadded mode: encrypting pads with zero bytes to the next
/// block (a whole block when the input is aligned, as BouncyCastle does);
/// decrypting drops the zero bytes that end the last block.
fn zero_padded_final(vm: &mut Vm, args: &[JValue], transformation: &str, mode: u8) -> R {
    let Some(original) = CIPHER_FINAL_RANGE.get() else {
        return Err(npe(vm));
    };
    let mut input = byte_range(vm, args[1], args[2], args[3])?;
    if mode == 1 {
        let padding = 16 - input.len() % 16;
        input.resize(input.len() + padding, 0);
    }
    let unpadded = transformation.replace("ZEROBYTEPADDING", "NOPADDING");
    let receiver = args[0].as_obj() as usize;
    let swap = |vm: &mut Vm, to: &str| {
        if let Some(Native::CipherState { transformation, .. }) =
            vm.arena.objects[receiver].native.as_mut()
        {
            *transformation = to.to_string();
        }
    };
    let length = input.len() as i32;
    let array = byte_array(vm, &input)?;
    swap(vm, &unpadded);
    let result = original(vm, &[args[0], array, JValue::Int(0), JValue::Int(length)]);
    swap(vm, transformation);
    let output = result?;
    if mode != 2 {
        return Ok(output);
    }
    let mut plain = bytes(vm, output)?;
    let keep = plain.len().saturating_sub(16);
    while plain.len() > keep && plain.last() == Some(&0) {
        plain.pop();
    }
    byte_array(vm, &plain)
}

fn cipher_final(vm: &mut Vm, args: &[JValue]) -> R {
    let length = bytes(vm, args[1])?.len() as i32;
    cipher_final_range(vm, &[args[0], args[1], JValue::Int(0), JValue::Int(length)])
}

fn aes_ctr(key: &[u8], iv: &[u8], data: &[u8]) -> Result<Vec<u8>, &'static str> {
    use ctr::cipher::{KeyIvInit as _, StreamCipher as _};
    if iv.len() != 16 {
        return Err("AES/CTR needs a 16 byte IV");
    }
    let mut out = data.to_vec();
    match key.len() {
        16 => ctr::Ctr128BE::<aes::Aes128>::new_from_slices(key, iv)
            .map_err(|_| "invalid key")?
            .apply_keystream(&mut out),
        24 => ctr::Ctr128BE::<aes::Aes192>::new_from_slices(key, iv)
            .map_err(|_| "invalid key")?
            .apply_keystream(&mut out),
        32 => ctr::Ctr128BE::<aes::Aes256>::new_from_slices(key, iv)
            .map_err(|_| "invalid key")?
            .apply_keystream(&mut out),
        _ => return Err("AES key must be 16, 24 or 32 bytes"),
    }
    Ok(out)
}

fn oaep_encrypt(
    key: &rsa::PublicKey,
    digest: Hash,
    mgf: Hash,
    label: &[u8],
    data: &[u8],
) -> Option<Vec<u8>> {
    macro_rules! with {
        ($d:ty, $m:ty) => {
            key.encrypt(
                &mut SysRng,
                rsa::Oaep::<$d, $m>::new_with_mgf_hash_and_label(label.to_vec()),
                data,
            )
            .ok()
        };
    }
    macro_rules! mgf {
        ($d:ty) => {
            match mgf {
                Hash::Sha1 => with!($d, Sha1),
                Hash::Sha256 => with!($d, Sha256),
                Hash::Sha384 => with!($d, Sha384),
                Hash::Sha512 => with!($d, Sha512),
                Hash::Sha224 => with!($d, Sha224),
                Hash::None => None,
            }
        };
    }
    match digest {
        Hash::Sha1 => mgf!(Sha1),
        Hash::Sha224 => mgf!(Sha224),
        Hash::Sha256 => mgf!(Sha256),
        Hash::Sha384 => mgf!(Sha384),
        Hash::Sha512 => mgf!(Sha512),
        Hash::None => None,
    }
}

fn oaep_decrypt(
    key: &rsa::PrivateKey,
    digest: Hash,
    mgf: Hash,
    label: &[u8],
    data: &[u8],
) -> Option<Vec<u8>> {
    macro_rules! with {
        ($d:ty, $m:ty) => {
            key.decrypt(
                rsa::Oaep::<$d, $m>::new_with_mgf_hash_and_label(label.to_vec()),
                data,
            )
            .ok()
        };
    }
    macro_rules! mgf {
        ($d:ty) => {
            match mgf {
                Hash::Sha1 => with!($d, Sha1),
                Hash::Sha256 => with!($d, Sha256),
                Hash::Sha384 => with!($d, Sha384),
                Hash::Sha512 => with!($d, Sha512),
                Hash::Sha224 => with!($d, Sha224),
                Hash::None => None,
            }
        };
    }
    match digest {
        Hash::Sha1 => mgf!(Sha1),
        Hash::Sha224 => mgf!(Sha224),
        Hash::Sha256 => mgf!(Sha256),
        Hash::Sha384 => mgf!(Sha384),
        Hash::Sha512 => mgf!(Sha512),
        Hash::None => None,
    }
}

/// `m^e mod n` for a public key, as `k` big-endian bytes.
fn rsa_public_raw(key: &rsa::PublicKey, data: &[u8]) -> Option<Vec<u8>> {
    let k = key.size();
    if data.len() > k {
        return None;
    }
    let message = rsa::BoxedUint::from_be_slice(data, key.n_bits_precision()).ok()?;
    if message >= *key.n().as_ref() {
        return None;
    }
    let result = rsa::hazmat::rsa_encrypt(key, &message).ok()?;
    Some(left_pad(&result.to_be_bytes(), k))
}

/// `c^d mod n` for a private key (blinded), as `k` big-endian bytes.
fn rsa_private_raw(key: &rsa::PrivateKey, data: &[u8]) -> Option<Vec<u8>> {
    let k = key.size();
    if data.len() > k {
        return None;
    }
    let cipher = rsa::BoxedUint::from_be_slice(data, key.n_bits_precision()).ok()?;
    if cipher >= *key.n().as_ref() {
        return None;
    }
    let result = rsa::hazmat::rsa_decrypt_and_check(key, Some(&mut SysRng), &cipher).ok()?;
    Some(left_pad(&result.to_be_bytes(), k))
}

fn left_pad(data: &[u8], width: usize) -> Vec<u8> {
    if data.len() >= width {
        return data[data.len() - width..].to_vec();
    }
    let mut out = vec![0; width - data.len()];
    out.extend_from_slice(data);
    out
}

/// PKCS#1 v1.5 type 1 (signature) padding: 00 01 FF…FF 00 message.
fn strip_type1(block: &[u8]) -> Option<Vec<u8>> {
    if block.len() < 11 || block[0] != 0 || block[1] != 1 {
        return None;
    }
    let separator = block[2..].iter().position(|byte| *byte != 0xff)? + 2;
    if separator < 10 || block[separator] != 0 {
        return None;
    }
    Some(block[separator + 1..].to_vec())
}

fn rsa_final(
    vm: &mut Vm,
    transformation: &str,
    mode: i32,
    der: &[u8],
    params: &[u8],
    label: &[u8],
    input: &[u8],
) -> Result<Vec<u8>, NatErr> {
    let (_, padding) = rsa_transformation(transformation).ok_or_else(|| npe(vm))?;
    if params.len() != 3 || der.is_empty() {
        return Err(fail(vm, ILLEGAL_STATE, "Cipher not initialized"));
    }
    let public = params[0] == 1;
    let (digest, mgf) = (hash_from_code(params[1]), hash_from_code(params[2]));
    let output = match (padding, mode, public) {
        (Padding::Pkcs1, ENCRYPT_MODE, true) => {
            let key = rsa_public_of(vm, der)?;
            key.encrypt(&mut SysRng, rsa::Pkcs1v15Encrypt, input).ok()
        }
        (Padding::Pkcs1, ENCRYPT_MODE, false) => {
            let key = rsa_private_of(vm, der)?;
            key.sign(rsa::Pkcs1v15Sign::new_unprefixed(), input).ok()
        }
        (Padding::Pkcs1, _, false) => {
            let key = rsa_private_of(vm, der)?;
            key.decrypt(rsa::Pkcs1v15Encrypt, input).ok()
        }
        (Padding::Pkcs1, _, true) => {
            let key = rsa_public_of(vm, der)?;
            rsa_public_raw(&key, input).and_then(|block| strip_type1(&block))
        }
        (Padding::None, _, true) => {
            let key = rsa_public_of(vm, der)?;
            rsa_public_raw(&key, input)
        }
        (Padding::None, _, false) => {
            let key = rsa_private_of(vm, der)?;
            rsa_private_raw(&key, input)
        }
        (Padding::Oaep(_), ENCRYPT_MODE, _) => {
            let key = rsa_public_of(vm, der)?;
            oaep_encrypt(&key, digest, mgf, label, input)
        }
        (Padding::Oaep(_), _, _) => {
            let key = rsa_private_of(vm, der)?;
            oaep_decrypt(&key, digest, mgf, label, input)
        }
    };
    output.ok_or_else(|| {
        if mode == ENCRYPT_MODE {
            fail(vm, ILLEGAL_BLOCK_SIZE, "data too large for the RSA key")
        } else {
            fail(vm, BAD_PADDING, "decryption error")
        }
    })
}

// ---- Mac: incremental updates ----

static MAC_FINAL: OnceLock<NativeFn> = OnceLock::new();
static MAC_INIT: OnceLock<NativeFn> = OnceLock::new();

fn mac_buffer(vm: &mut Vm, this: JValue) -> Result<Vec<u8>, NatErr> {
    let id = object(vm, this)?;
    match vm.arena.objects[id as usize].fields.first().copied() {
        Some(array @ JValue::Obj(_)) => bytes(vm, array),
        _ => Ok(Vec::new()),
    }
}

fn set_mac_buffer(vm: &mut Vm, this: JValue, data: &[u8]) -> Result<(), NatErr> {
    let id = object(vm, this)?;
    let value = if data.is_empty() {
        JValue::Null
    } else {
        byte_array(vm, data)?
    };
    vm.arena.objects[id as usize].fields = vec![value];
    Ok(())
}

fn mac_append(vm: &mut Vm, this: JValue, more: &[u8]) -> R {
    if !matches!(vm.payload_of(this), Some(Native::Mac { .. })) {
        return Err(npe(vm));
    }
    let mut data = mac_buffer(vm, this)?;
    if data.len() + more.len() > 64 * 1024 * 1024 {
        return Err(fail(vm, ILLEGAL_STATE, "Mac input too large"));
    }
    data.extend_from_slice(more);
    set_mac_buffer(vm, this, &data)?;
    Ok(JValue::Null)
}

fn mac_update_byte(vm: &mut Vm, args: &[JValue]) -> R {
    mac_append(vm, args[0], &[args[1].as_int() as u8])
}

fn mac_update(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes(vm, args[1])?;
    mac_append(vm, args[0], &data)
}

fn mac_update_range(vm: &mut Vm, args: &[JValue]) -> R {
    let data = byte_range(vm, args[1], args[2], args[3])?;
    mac_append(vm, args[0], &data)
}

fn mac_finish(vm: &mut Vm, this: JValue, tail: &[u8]) -> R {
    let mut data = mac_buffer(vm, this)?;
    data.extend_from_slice(tail);
    set_mac_buffer(vm, this, &[])?;
    let array = byte_array(vm, &data)?;
    match MAC_FINAL.get() {
        Some(original) => original(vm, &[this, array]),
        None => Err(npe(vm)),
    }
}

fn mac_final(vm: &mut Vm, args: &[JValue]) -> R {
    mac_finish(vm, args[0], &[])
}

fn mac_final_input(vm: &mut Vm, args: &[JValue]) -> R {
    let data = bytes(vm, args[1])?;
    mac_finish(vm, args[0], &data)
}

fn mac_reset(vm: &mut Vm, args: &[JValue]) -> R {
    set_mac_buffer(vm, args[0], &[])?;
    Ok(JValue::Null)
}

fn mac_init(vm: &mut Vm, args: &[JValue]) -> R {
    set_mac_buffer(vm, args[0], &[])?;
    match MAC_INIT.get() {
        Some(original) => original(vm, args),
        None => Err(npe(vm)),
    }
}

fn mac_length(vm: &mut Vm, args: &[JValue]) -> R {
    let algorithm = match vm.payload_of(args[0]) {
        Some(Native::Mac { algorithm, .. }) => algorithm.to_ascii_uppercase(),
        _ => return Err(npe(vm)),
    };
    let length = if algorithm.contains("SHA512") {
        64
    } else if algorithm.contains("SHA384") {
        48
    } else if algorithm.contains("SHA256") {
        32
    } else if algorithm.contains("SHA1") {
        20
    } else if algorithm.contains("MD5") {
        16
    } else {
        0
    };
    Ok(JValue::Int(length))
}

// ---- BigInteger ----

fn big_integer_signum_magnitude(vm: &mut Vm, args: &[JValue]) -> R {
    let signum = args[1].as_int();
    let magnitude = bytes(vm, args[2])?;
    let zero = magnitude.iter().all(|byte| *byte == 0);
    let sign = match signum {
        -1 => Sign::Minus,
        1 => Sign::Plus,
        0 if zero => Sign::NoSign,
        0 => return Err(fail(vm, NUMBER_FORMAT, "signum-magnitude mismatch")),
        _ => return Err(fail(vm, NUMBER_FORMAT, "Invalid signum value")),
    };
    let number = if zero {
        BigInt::default()
    } else {
        BigInt::from_bytes_be(sign, &magnitude)
    };
    set_native(vm, args[0], Native::BigInt(number))
}

fn install_big_integer_constants(vm: &mut Vm) -> Result<(), JvmError> {
    for (name, value) in [("ZERO", 0), ("ONE", 1), ("TWO", 2), ("TEN", 10)] {
        let number = vm.alloc_native(BIG_INTEGER, Native::BigInt(BigInt::from(value)))?;
        super::multipart_compat::static_value(vm, BIG_INTEGER, name, BIG_INTEGER, number)?;
    }
    Ok(())
}

// ---- exceptions ----

fn exception_init(vm: &mut Vm, args: &[JValue]) -> R {
    let message = args.get(1).and_then(|value| vm.str_of_jvalue(*value));
    set_native(
        vm,
        args[0],
        Native::Throwable {
            message,
            cause: JValue::Null,
        },
    )
}

fn exception_init_cause(vm: &mut Vm, args: &[JValue]) -> R {
    let message = vm.str_of_jvalue(args[1]);
    set_native(
        vm,
        args[0],
        Native::Throwable {
            message,
            cause: args[2],
        },
    )
}

fn install_exceptions(vm: &mut Vm) -> Result<(), JvmError> {
    for &(class, parent) in EXCEPTIONS {
        let synthesized = vm.ensure_class_by_desc(class).is_err();
        if synthesized {
            register(vm, class, "<init>", "()V", true, exception_init)?;
            register(
                vm,
                class,
                "<init>",
                "(Ljava/lang/String;)V",
                true,
                exception_init,
            )?;
            register(
                vm,
                class,
                "<init>",
                "(Ljava/lang/String;Ljava/lang/Throwable;)V",
                true,
                exception_init_cause,
            )?;
        }
        let id = vm.ensure_class_by_desc(class)?;
        let parent = vm.ensure_class_by_desc(parent)?;
        let object = vm.ensure_class_by_desc("Ljava/lang/Object;")?;
        if synthesized || vm.classes[id as usize].superclass == Some(object) {
            vm.classes[id as usize].superclass = Some(parent);
        }
    }
    Ok(())
}

// ---- install ----

fn mark_interface(vm: &mut Vm, desc: &str) -> Result<u32, JvmError> {
    let id = vm.ensure_class_by_desc(desc)?;
    vm.classes[id as usize].is_interface = true;
    vm.classes[id as usize].is_abstract = true;
    Ok(id)
}

fn add_interfaces(vm: &mut Vm, class: &str, interfaces: &[&str]) -> Result<(), JvmError> {
    let id = vm.ensure_class_by_desc(class)?;
    for interface in interfaces {
        let interface = vm.ensure_class_by_desc(interface)?;
        if !vm.classes[id as usize].interfaces.contains(&interface) {
            vm.classes[id as usize].interfaces.push(interface);
        }
    }
    Ok(())
}

/// Replaces `class.name sig` with `wrapper`, remembering dexvm's version.
fn wrap(
    vm: &mut Vm,
    slot: &OnceLock<NativeFn>,
    class: &'static str,
    name: &'static str,
    sig: &'static str,
    instance: bool,
    wrapper: NativeFn,
) -> Result<(), JvmError> {
    if let Some(current) = existing(vm, class, name, sig) {
        if current as usize != wrapper as usize {
            let _ = slot.set(current);
        }
    }
    register(vm, class, name, sig, instance, wrapper)
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    install_exceptions(vm)?;

    // Key interfaces, then the concrete key classes that implement them.
    let bytes_sig = "()[B";
    for interface in [
        KEY,
        PUBLIC_KEY,
        PRIVATE_KEY,
        SECRET_KEY,
        RSA_KEY,
        RSA_PUBLIC_KEY,
        RSA_PRIVATE_KEY,
        EC_KEY,
        EC_PUBLIC_KEY,
        EC_PRIVATE_KEY,
    ] {
        register(vm, interface, "getEncoded", bytes_sig, true, key_encoded)?;
        register(
            vm,
            interface,
            "getFormat",
            "()Ljava/lang/String;",
            true,
            key_format,
        )?;
    }
    register(
        vm,
        KEY,
        "getAlgorithm",
        "()Ljava/lang/String;",
        true,
        key_algorithm,
    )?;
    register(
        vm,
        RSA_KEY,
        "getModulus",
        "()Ljava/math/BigInteger;",
        true,
        rsa_modulus,
    )?;
    register(
        vm,
        RSA_PUBLIC_KEY,
        "getPublicExponent",
        "()Ljava/math/BigInteger;",
        true,
        rsa_public_exponent,
    )?;
    register(
        vm,
        RSA_PRIVATE_KEY,
        "getPrivateExponent",
        "()Ljava/math/BigInteger;",
        true,
        rsa_private_exponent,
    )?;
    register(
        vm,
        EC_KEY,
        "getParams",
        "()Ljava/security/spec/ECParameterSpec;",
        true,
        ec_params,
    )?;
    register(
        vm,
        EC_PUBLIC_KEY,
        "getW",
        "()Ljava/security/spec/ECPoint;",
        true,
        ec_w,
    )?;
    register(
        vm,
        EC_PRIVATE_KEY,
        "getS",
        "()Ljava/math/BigInteger;",
        true,
        ec_s,
    )?;
    for interface in [
        KEY,
        PUBLIC_KEY,
        PRIVATE_KEY,
        SECRET_KEY,
        RSA_KEY,
        RSA_PUBLIC_KEY,
        RSA_PRIVATE_KEY,
        EC_KEY,
        EC_PUBLIC_KEY,
        EC_PRIVATE_KEY,
    ] {
        mark_interface(vm, interface)?;
    }
    add_interfaces(vm, PUBLIC_KEY, &[KEY])?;
    add_interfaces(vm, PRIVATE_KEY, &[KEY])?;
    add_interfaces(vm, SECRET_KEY, &[KEY])?;
    add_interfaces(vm, RSA_PUBLIC_KEY, &[PUBLIC_KEY, RSA_KEY])?;
    add_interfaces(vm, RSA_PRIVATE_KEY, &[PRIVATE_KEY, RSA_KEY])?;
    add_interfaces(vm, EC_PUBLIC_KEY, &[PUBLIC_KEY, EC_KEY])?;
    add_interfaces(vm, EC_PRIVATE_KEY, &[PRIVATE_KEY, EC_KEY])?;
    for kind in Kind::ALL {
        let class = kind.class();
        register(vm, class, "getEncoded", bytes_sig, true, key_encoded)?;
        register(
            vm,
            class,
            "getAlgorithm",
            "()Ljava/lang/String;",
            true,
            key_algorithm,
        )?;
        register(
            vm,
            class,
            "getFormat",
            "()Ljava/lang/String;",
            true,
            key_format,
        )?;
        register(vm, class, "hashCode", "()I", true, key_hash)?;
        register(
            vm,
            class,
            "equals",
            "(Ljava/lang/Object;)Z",
            true,
            key_equals,
        )?;
        match kind {
            Kind::RsaPublic => {
                register(
                    vm,
                    class,
                    "getModulus",
                    "()Ljava/math/BigInteger;",
                    true,
                    rsa_modulus,
                )?;
                register(
                    vm,
                    class,
                    "getPublicExponent",
                    "()Ljava/math/BigInteger;",
                    true,
                    rsa_public_exponent,
                )?;
            }
            Kind::RsaPrivate => {
                register(
                    vm,
                    class,
                    "getModulus",
                    "()Ljava/math/BigInteger;",
                    true,
                    rsa_modulus,
                )?;
                register(
                    vm,
                    class,
                    "getPublicExponent",
                    "()Ljava/math/BigInteger;",
                    true,
                    rsa_public_exponent,
                )?;
                register(
                    vm,
                    class,
                    "getPrivateExponent",
                    "()Ljava/math/BigInteger;",
                    true,
                    rsa_private_exponent,
                )?;
            }
            Kind::EcPublic => {
                register(
                    vm,
                    class,
                    "getW",
                    "()Ljava/security/spec/ECPoint;",
                    true,
                    ec_w,
                )?;
                register(
                    vm,
                    class,
                    "getParams",
                    "()Ljava/security/spec/ECParameterSpec;",
                    true,
                    ec_params,
                )?;
            }
            Kind::EcPrivate => {
                register(vm, class, "getS", "()Ljava/math/BigInteger;", true, ec_s)?;
                register(
                    vm,
                    class,
                    "getParams",
                    "()Ljava/security/spec/ECParameterSpec;",
                    true,
                    ec_params,
                )?;
            }
        }
        add_interfaces(vm, class, &kind.interfaces())?;
    }
    if existing(vm, SECRET_KEY_SPEC, "getEncoded", bytes_sig).is_none() {
        register(
            vm,
            SECRET_KEY_SPEC,
            "getEncoded",
            bytes_sig,
            true,
            key_encoded,
        )?;
    }
    add_interfaces(vm, SECRET_KEY_SPEC, &[SECRET_KEY, KEY])?;

    // KeyPair, KeyFactory, KeyPairGenerator, AlgorithmParameters.
    register(
        vm,
        KEY_PAIR,
        "<init>",
        "(Ljava/security/PublicKey;Ljava/security/PrivateKey;)V",
        true,
        key_pair_init,
    )?;
    register(
        vm,
        KEY_PAIR,
        "getPublic",
        "()Ljava/security/PublicKey;",
        true,
        key_pair_public,
    )?;
    register(
        vm,
        KEY_PAIR,
        "getPrivate",
        "()Ljava/security/PrivateKey;",
        true,
        key_pair_private,
    )?;
    register(
        vm,
        KEY_FACTORY,
        "getInstance",
        "(Ljava/lang/String;)Ljava/security/KeyFactory;",
        false,
        key_factory_instance,
    )?;
    register(
        vm,
        KEY_FACTORY,
        "getInstance",
        "(Ljava/lang/String;Ljava/lang/String;)Ljava/security/KeyFactory;",
        false,
        key_factory_instance,
    )?;
    register(
        vm,
        KEY_FACTORY,
        "getAlgorithm",
        "()Ljava/lang/String;",
        true,
        key_factory_algorithm,
    )?;
    register(
        vm,
        KEY_FACTORY,
        "generatePublic",
        "(Ljava/security/spec/KeySpec;)Ljava/security/PublicKey;",
        true,
        key_factory_public,
    )?;
    register(
        vm,
        KEY_FACTORY,
        "generatePrivate",
        "(Ljava/security/spec/KeySpec;)Ljava/security/PrivateKey;",
        true,
        key_factory_private,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "getInstance",
        "(Ljava/lang/String;)Ljava/security/KeyPairGenerator;",
        false,
        generator_instance,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "getInstance",
        "(Ljava/lang/String;Ljava/lang/String;)Ljava/security/KeyPairGenerator;",
        false,
        generator_instance,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "initialize",
        "(I)V",
        true,
        generator_size,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "initialize",
        "(ILjava/security/SecureRandom;)V",
        true,
        generator_size,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "initialize",
        "(Ljava/security/spec/AlgorithmParameterSpec;)V",
        true,
        generator_spec,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "initialize",
        "(Ljava/security/spec/AlgorithmParameterSpec;Ljava/security/SecureRandom;)V",
        true,
        generator_spec,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "generateKeyPair",
        "()Ljava/security/KeyPair;",
        true,
        generate_key_pair,
    )?;
    register(
        vm,
        KEY_PAIR_GENERATOR,
        "genKeyPair",
        "()Ljava/security/KeyPair;",
        true,
        generate_key_pair,
    )?;
    register(
        vm,
        ALGORITHM_PARAMETERS,
        "getInstance",
        "(Ljava/lang/String;)Ljava/security/AlgorithmParameters;",
        false,
        parameters_instance,
    )?;
    register(
        vm,
        ALGORITHM_PARAMETERS,
        "init",
        "(Ljava/security/spec/AlgorithmParameterSpec;)V",
        true,
        parameters_init,
    )?;
    register(
        vm,
        ALGORITHM_PARAMETERS,
        "getParameterSpec",
        "(Ljava/lang/Class;)Ljava/security/spec/AlgorithmParameterSpec;",
        true,
        parameters_spec,
    )?;
    register(
        vm,
        ALGORITHM_PARAMETERS,
        "getAlgorithm",
        "()Ljava/lang/String;",
        true,
        parameters_algorithm,
    )?;

    // Key and parameter specs.
    for spec in [X509_SPEC, PKCS8_SPEC] {
        register(vm, spec, "<init>", "([B)V", true, encoded_spec_init)?;
        register(
            vm,
            spec,
            "<init>",
            "([BLjava/lang/String;)V",
            true,
            encoded_spec_init,
        )?;
        register(vm, spec, "getEncoded", bytes_sig, true, key_encoded)?;
    }
    register(
        vm,
        X509_SPEC,
        "getFormat",
        "()Ljava/lang/String;",
        true,
        x509_format,
    )?;
    register(
        vm,
        PKCS8_SPEC,
        "getFormat",
        "()Ljava/lang/String;",
        true,
        pkcs8_format,
    )?;
    register(
        vm,
        RSA_PUBLIC_SPEC,
        "<init>",
        "(Ljava/math/BigInteger;Ljava/math/BigInteger;)V",
        true,
        two_parts,
    )?;
    register(
        vm,
        RSA_PUBLIC_SPEC,
        "getModulus",
        "()Ljava/math/BigInteger;",
        true,
        first_part,
    )?;
    register(
        vm,
        RSA_PUBLIC_SPEC,
        "getPublicExponent",
        "()Ljava/math/BigInteger;",
        true,
        second_part,
    )?;
    register(
        vm,
        RSA_KEYGEN_SPEC,
        "<init>",
        "(ILjava/math/BigInteger;)V",
        true,
        rsa_keygen_spec_init,
    )?;
    register(
        vm,
        RSA_KEYGEN_SPEC,
        "getKeysize",
        "()I",
        true,
        rsa_keygen_spec_size,
    )?;
    register(
        vm,
        RSA_KEYGEN_SPEC,
        "getPublicExponent",
        "()Ljava/math/BigInteger;",
        true,
        second_part,
    )?;
    register(
        vm,
        EC_GEN_SPEC,
        "<init>",
        "(Ljava/lang/String;)V",
        true,
        one_part,
    )?;
    register(
        vm,
        EC_GEN_SPEC,
        "getName",
        "()Ljava/lang/String;",
        true,
        first_part,
    )?;
    register(
        vm,
        EC_POINT,
        "<init>",
        "(Ljava/math/BigInteger;Ljava/math/BigInteger;)V",
        true,
        two_parts,
    )?;
    register(
        vm,
        EC_POINT,
        "getAffineX",
        "()Ljava/math/BigInteger;",
        true,
        first_part,
    )?;
    register(
        vm,
        EC_POINT,
        "getAffineY",
        "()Ljava/math/BigInteger;",
        true,
        second_part,
    )?;
    register(
        vm,
        EC_PUBLIC_SPEC,
        "<init>",
        "(Ljava/security/spec/ECPoint;Ljava/security/spec/ECParameterSpec;)V",
        true,
        two_parts,
    )?;
    register(
        vm,
        EC_PUBLIC_SPEC,
        "getW",
        "()Ljava/security/spec/ECPoint;",
        true,
        first_part,
    )?;
    register(
        vm,
        EC_PUBLIC_SPEC,
        "getParams",
        "()Ljava/security/spec/ECParameterSpec;",
        true,
        second_part,
    )?;
    register(
        vm,
        EC_PRIVATE_SPEC,
        "<init>",
        "(Ljava/math/BigInteger;Ljava/security/spec/ECParameterSpec;)V",
        true,
        two_parts,
    )?;
    register(
        vm,
        EC_PRIVATE_SPEC,
        "getS",
        "()Ljava/math/BigInteger;",
        true,
        first_part,
    )?;
    register(
        vm,
        EC_PRIVATE_SPEC,
        "getParams",
        "()Ljava/security/spec/ECParameterSpec;",
        true,
        second_part,
    )?;
    register(
        vm,
        EC_PARAMETER_SPEC,
        "<init>",
        "(Ljava/security/spec/EllipticCurve;Ljava/security/spec/ECPoint;Ljava/math/BigInteger;I)V",
        true,
        ec_parameter_spec_init,
    )?;
    register(
        vm,
        EC_PARAMETER_SPEC,
        "getCurve",
        "()Ljava/security/spec/EllipticCurve;",
        true,
        first_part,
    )?;
    register(
        vm,
        EC_PARAMETER_SPEC,
        "getGenerator",
        "()Ljava/security/spec/ECPoint;",
        true,
        second_part,
    )?;
    register(
        vm,
        EC_PARAMETER_SPEC,
        "getOrder",
        "()Ljava/math/BigInteger;",
        true,
        third_part,
    )?;
    register(
        vm,
        EC_PARAMETER_SPEC,
        "getCofactor",
        "()I",
        true,
        ec_parameter_spec_cofactor,
    )?;
    register(
        vm,
        ELLIPTIC_CURVE,
        "<init>",
        "(Ljava/security/spec/ECField;Ljava/math/BigInteger;Ljava/math/BigInteger;)V",
        true,
        elliptic_curve_init,
    )?;
    register(
        vm,
        ELLIPTIC_CURVE,
        "<init>",
        "(Ljava/security/spec/ECField;Ljava/math/BigInteger;Ljava/math/BigInteger;[B)V",
        true,
        elliptic_curve_init,
    )?;
    register(
        vm,
        ELLIPTIC_CURVE,
        "getField",
        "()Ljava/security/spec/ECField;",
        true,
        first_part,
    )?;
    register(
        vm,
        ELLIPTIC_CURVE,
        "getA",
        "()Ljava/math/BigInteger;",
        true,
        second_part,
    )?;
    register(
        vm,
        ELLIPTIC_CURVE,
        "getB",
        "()Ljava/math/BigInteger;",
        true,
        third_part,
    )?;
    register(vm, EC_FIELD, "getFieldSize", "()I", true, field_size)?;
    register(
        vm,
        EC_FIELD_FP,
        "<init>",
        "(Ljava/math/BigInteger;)V",
        true,
        one_part,
    )?;
    register(
        vm,
        EC_FIELD_FP,
        "getP",
        "()Ljava/math/BigInteger;",
        true,
        first_part,
    )?;
    register(vm, EC_FIELD_FP, "getFieldSize", "()I", true, field_size)?;
    mark_interface(vm, EC_FIELD)?;
    add_interfaces(vm, EC_FIELD_FP, &[EC_FIELD])?;

    // KeyAgreement and Signature.
    register(
        vm,
        KEY_AGREEMENT,
        "getInstance",
        "(Ljava/lang/String;)Ljavax/crypto/KeyAgreement;",
        false,
        agreement_instance,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "getInstance",
        "(Ljava/lang/String;Ljava/lang/String;)Ljavax/crypto/KeyAgreement;",
        false,
        agreement_instance,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "init",
        "(Ljava/security/Key;)V",
        true,
        agreement_init,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "init",
        "(Ljava/security/Key;Ljava/security/SecureRandom;)V",
        true,
        agreement_init,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "init",
        "(Ljava/security/Key;Ljava/security/spec/AlgorithmParameterSpec;)V",
        true,
        agreement_init,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "doPhase",
        "(Ljava/security/Key;Z)Ljava/security/Key;",
        true,
        agreement_phase,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "generateSecret",
        bytes_sig,
        true,
        agreement_secret,
    )?;
    register(
        vm,
        KEY_AGREEMENT,
        "generateSecret",
        "(Ljava/lang/String;)Ljavax/crypto/SecretKey;",
        true,
        agreement_secret_key,
    )?;
    register(
        vm,
        SIGNATURE,
        "getInstance",
        "(Ljava/lang/String;)Ljava/security/Signature;",
        false,
        signature_instance,
    )?;
    register(
        vm,
        SIGNATURE,
        "getInstance",
        "(Ljava/lang/String;Ljava/lang/String;)Ljava/security/Signature;",
        false,
        signature_instance,
    )?;
    register(
        vm,
        SIGNATURE,
        "getAlgorithm",
        "()Ljava/lang/String;",
        true,
        signature_algorithm_name,
    )?;
    register(
        vm,
        SIGNATURE,
        "initSign",
        "(Ljava/security/PrivateKey;)V",
        true,
        signature_init_sign,
    )?;
    register(
        vm,
        SIGNATURE,
        "initSign",
        "(Ljava/security/PrivateKey;Ljava/security/SecureRandom;)V",
        true,
        signature_init_sign,
    )?;
    register(
        vm,
        SIGNATURE,
        "initVerify",
        "(Ljava/security/PublicKey;)V",
        true,
        signature_init_verify,
    )?;
    register(vm, SIGNATURE, "update", "(B)V", true, signature_update_byte)?;
    register(vm, SIGNATURE, "update", "([B)V", true, signature_update)?;
    register(
        vm,
        SIGNATURE,
        "update",
        "([BII)V",
        true,
        signature_update_range,
    )?;
    register(vm, SIGNATURE, "sign", bytes_sig, true, signature_sign)?;
    register(vm, SIGNATURE, "verify", "([B)Z", true, signature_verify)?;

    // OAEP parameters and the Cipher additions.
    register(
        vm,
        MGF1_SPEC,
        "<init>",
        "(Ljava/lang/String;)V",
        true,
        mgf1_init,
    )?;
    register(
        vm,
        MGF1_SPEC,
        "getDigestAlgorithm",
        "()Ljava/lang/String;",
        true,
        first_part,
    )?;
    register(vm, OAEP_SPEC, "<init>", "(Ljava/lang/String;Ljava/lang/String;Ljava/security/spec/AlgorithmParameterSpec;Ljavax/crypto/spec/PSource;)V", true, oaep_init)?;
    register(
        vm,
        OAEP_SPEC,
        "getDigestAlgorithm",
        "()Ljava/lang/String;",
        true,
        first_part,
    )?;
    register(
        vm,
        OAEP_SPEC,
        "getMGFAlgorithm",
        "()Ljava/lang/String;",
        true,
        second_part,
    )?;
    register(
        vm,
        OAEP_SPEC,
        "getMGFParameters",
        "()Ljava/security/spec/AlgorithmParameterSpec;",
        true,
        third_part,
    )?;
    register(vm, PSPECIFIED, "<init>", "([B)V", true, pspecified_init)?;
    register(
        vm,
        PSPECIFIED,
        "getValue",
        bytes_sig,
        true,
        pspecified_value,
    )?;
    register(
        vm,
        PSOURCE,
        "getAlgorithm",
        "()Ljava/lang/String;",
        true,
        psource_name,
    )?;
    let psource = vm.ensure_class_by_desc(PSOURCE)?;
    let pspecified = vm.ensure_class_by_desc(PSPECIFIED)?;
    vm.classes[pspecified as usize].superclass = Some(psource);
    install_oaep_constants(vm)?;

    wrap(
        vm,
        &CIPHER_INSTANCE,
        CIPHER,
        "getInstance",
        "(Ljava/lang/String;)Ljavax/crypto/Cipher;",
        false,
        cipher_instance,
    )?;
    register(
        vm,
        CIPHER,
        "getInstance",
        "(Ljava/lang/String;Ljava/lang/String;)Ljavax/crypto/Cipher;",
        false,
        cipher_instance_provider,
    )?;
    register(
        vm,
        CIPHER,
        "getInstance",
        "(Ljava/lang/String;Ljava/security/Provider;)Ljavax/crypto/Cipher;",
        false,
        cipher_instance_provider,
    )?;
    wrap(
        vm,
        &CIPHER_INIT_KEY,
        CIPHER,
        "init",
        "(ILjava/security/Key;)V",
        true,
        cipher_init_key,
    )?;
    wrap(
        vm,
        &CIPHER_INIT_SPEC,
        CIPHER,
        "init",
        "(ILjava/security/Key;Ljava/security/spec/AlgorithmParameterSpec;)V",
        true,
        cipher_init_spec,
    )?;
    register(
        vm,
        CIPHER,
        "init",
        "(ILjava/security/Key;Ljava/security/SecureRandom;)V",
        true,
        cipher_init_random,
    )?;
    wrap(
        vm,
        &CIPHER_FINAL_RANGE,
        CIPHER,
        "doFinal",
        "([BII)[B",
        true,
        cipher_final_range,
    )?;
    register(vm, CIPHER, "doFinal", "([B)[B", true, cipher_final)?;

    // Mac: buffered update(), doFinal() and the reported length.
    wrap(
        vm,
        &MAC_FINAL,
        MAC,
        "doFinal",
        "([B)[B",
        true,
        mac_final_input,
    )?;
    wrap(
        vm,
        &MAC_INIT,
        MAC,
        "init",
        "(Ljava/security/Key;)V",
        true,
        mac_init,
    )?;
    register(vm, MAC, "doFinal", bytes_sig, true, mac_final)?;
    register(vm, MAC, "update", "(B)V", true, mac_update_byte)?;
    register(vm, MAC, "update", "([B)V", true, mac_update)?;
    register(vm, MAC, "update", "([BII)V", true, mac_update_range)?;
    register(vm, MAC, "reset", "()V", true, mac_reset)?;
    register(vm, MAC, "getMacLength", "()I", true, mac_length)?;

    // BigInteger(signum, magnitude) and its constants.
    register(
        vm,
        BIG_INTEGER,
        "<init>",
        "(I[B)V",
        true,
        big_integer_signum_magnitude,
    )?;
    install_big_integer_constants(vm)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        install(&mut vm).unwrap();
        vm
    }

    fn string(vm: &mut Vm, value: &str) -> JValue {
        vm.alloc_string(value)
    }

    fn array(vm: &mut Vm, data: &[u8]) -> JValue {
        byte_array(vm, data).unwrap()
    }

    fn read(vm: &mut Vm, value: JValue) -> Vec<u8> {
        bytes(vm, value).unwrap()
    }

    fn new_object(vm: &mut Vm, class: &str) -> JValue {
        let id = vm.ensure_class_by_desc(class).unwrap();
        JValue::Obj(vm.alloc_instance(id).unwrap())
    }

    fn unhex(value: &str) -> Vec<u8> {
        (0..value.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&value[i..i + 2], 16).unwrap())
            .collect()
    }

    fn key_pair(vm: &mut Vm, algorithm: &str, size: i32) -> (JValue, JValue) {
        let name = string(vm, algorithm);
        let generator = generator_instance(vm, &[name]).unwrap();
        generator_size(vm, &[generator, JValue::Int(size)]).unwrap();
        let pair = generate_key_pair(vm, &[generator]).unwrap();
        (
            key_pair_public(vm, &[pair]).unwrap(),
            key_pair_private(vm, &[pair]).unwrap(),
        )
    }

    fn cipher(vm: &mut Vm, name: &str, mode: i32, key: JValue, spec: JValue) -> JValue {
        let name = string(vm, name);
        let cipher = cipher_instance(vm, &[name]).unwrap();
        if spec.is_null_ref() {
            cipher_init_key(vm, &[cipher, JValue::Int(mode), key]).unwrap();
        } else {
            cipher_init_spec(vm, &[cipher, JValue::Int(mode), key, spec]).unwrap();
        }
        cipher
    }

    fn run(vm: &mut Vm, cipher: JValue, data: &[u8]) -> Result<Vec<u8>, NatErr> {
        let input = array(vm, data);
        let output = cipher_final(vm, &[cipher, input])?;
        Ok(read(vm, output))
    }

    #[test]
    fn rsa_keys_round_trip_through_x509_and_encrypt_with_pkcs1_and_oaep() {
        let mut vm = vm();
        let (public, private) = key_pair(&mut vm, "RSA", 1024);
        let encoded = key_encoded(&mut vm, &[public]).unwrap();
        let encoded = read(&mut vm, encoded);
        assert_eq!(
            encoded[0], 0x30,
            "X.509 SubjectPublicKeyInfo is a DER sequence"
        );

        // KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(bytes))
        let spec = new_object(&mut vm, X509_SPEC);
        let spec_bytes = array(&mut vm, &encoded);
        encoded_spec_init(&mut vm, &[spec, spec_bytes]).unwrap();
        let rsa = string(&mut vm, "RSA");
        let factory = key_factory_instance(&mut vm, &[rsa]).unwrap();
        let rebuilt = key_factory_public(&mut vm, &[factory, spec]).unwrap();
        let again = key_encoded(&mut vm, &[rebuilt]).unwrap();
        assert_eq!(read(&mut vm, again), encoded);
        assert!(
            is(&mut vm, rebuilt, RSA_PUBLIC_KEY)
                && is(&mut vm, rebuilt, PUBLIC_KEY)
                && is(&mut vm, rebuilt, KEY)
        );

        let encrypt = cipher(
            &mut vm,
            "RSA/ECB/PKCS1Padding",
            ENCRYPT_MODE,
            rebuilt,
            JValue::Null,
        );
        let sealed = run(&mut vm, encrypt, b"chapter token").unwrap();
        assert_eq!(sealed.len(), 128);
        let decrypt = cipher(
            &mut vm,
            "RSA/ECB/PKCS1Padding",
            DECRYPT_MODE,
            private,
            JValue::Null,
        );
        assert_eq!(run(&mut vm, decrypt, &sealed).unwrap(), b"chapter token");
        // rsa rejects bad PKCS#1 padding implicitly (a pseudo-random result, not
        // an error), so garbage never reveals the plaintext either way.
        assert_ne!(
            run(&mut vm, decrypt, &[1u8; 128]).unwrap_or_default(),
            b"chapter token"
        );

        // A server signs with its private key; the source "decrypts" with the public key.
        let sign = cipher(
            &mut vm,
            "RSA/ECB/PKCS1Padding",
            ENCRYPT_MODE,
            private,
            JValue::Null,
        );
        let signed = run(&mut vm, sign, b"expires=1").unwrap();
        let recover = cipher(
            &mut vm,
            "RSA/ECB/PKCS1Padding",
            DECRYPT_MODE,
            public,
            JValue::Null,
        );
        assert_eq!(run(&mut vm, recover, &signed).unwrap(), b"expires=1");

        // OAEP with SHA-256 and MGF1-SHA256, the parameters Emaqi passes.
        let sha256 = string(&mut vm, "SHA-256");
        let mgf1 = string(&mut vm, "MGF1");
        let class = vm.ensure_class_by_desc(MGF1_SPEC).unwrap();
        let (name, ty) = (vm.intern("SHA256"), vm.intern(MGF1_SPEC));
        let (_, offset) = vm.classes[class as usize].static_fields[&(name, ty)];
        let mgf_spec = vm.classes[class as usize].statics[offset as usize];
        let pclass = vm.ensure_class_by_desc(PSPECIFIED).unwrap();
        let (name, ty) = (vm.intern("DEFAULT"), vm.intern(PSPECIFIED));
        let (_, offset) = vm.classes[pclass as usize].static_fields[&(name, ty)];
        let source = vm.classes[pclass as usize].statics[offset as usize];
        let oaep = new_object(&mut vm, OAEP_SPEC);
        oaep_init(&mut vm, &[oaep, sha256, mgf1, mgf_spec, source]).unwrap();
        let transformation = "RSA/ECB/OAEPWithSHA-256AndMGF1Padding";
        let encrypt = cipher(&mut vm, transformation, ENCRYPT_MODE, public, oaep);
        let sealed = run(&mut vm, encrypt, b"aes key material").unwrap();
        let decrypt = cipher(&mut vm, transformation, DECRYPT_MODE, private, oaep);
        assert_eq!(run(&mut vm, decrypt, &sealed).unwrap(), b"aes key material");
        let key = rsa_private(&{
            let der = key_encoded(&mut vm, &[private]).unwrap();
            read(&mut vm, der)
        })
        .unwrap();
        assert_eq!(
            key.decrypt(rsa::Oaep::<Sha256, Sha256>::new_with_mgf_hash(), &sealed)
                .unwrap(),
            b"aes key material",
            "matches an independent OAEP SHA-256/MGF1-SHA256 decryption"
        );
    }

    #[test]
    fn ecdh_agrees_and_points_round_trip_through_specs() {
        let mut vm = vm();
        let (alice_public, alice_private) = key_pair(&mut vm, "EC", 256);
        let (bob_public, bob_private) = key_pair(&mut vm, "EC", 256);

        // Rebuild Bob's key from its affine point, as Bilibili and Nexus do.
        let w = ec_w(&mut vm, &[bob_public]).unwrap();
        let ec = string(&mut vm, "EC");
        let parameters = parameters_instance(&mut vm, &[ec]).unwrap();
        let gen = new_object(&mut vm, EC_GEN_SPEC);
        let curve = string(&mut vm, "secp256r1");
        one_part(&mut vm, &[gen, curve]).unwrap();
        parameters_init(&mut vm, &[parameters, gen]).unwrap();
        let class = JValue::Null;
        let params = parameters_spec(&mut vm, &[parameters, class]).unwrap();
        let curve = part(&mut vm, params, 0).unwrap();
        let field = part(&mut vm, curve, 0).unwrap();
        let p = field_size(&mut vm, &[field]).unwrap();
        assert_eq!(p, JValue::Int(256));
        let x = part(&mut vm, w, 0).unwrap();
        let y = part(&mut vm, w, 1).unwrap();
        let point = new_object(&mut vm, EC_POINT);
        two_parts(&mut vm, &[point, x, y]).unwrap();
        let spec = new_object(&mut vm, EC_PUBLIC_SPEC);
        two_parts(&mut vm, &[spec, point, params]).unwrap();
        let factory = key_factory_instance(&mut vm, &[ec]).unwrap();
        let rebuilt = key_factory_public(&mut vm, &[factory, spec]).unwrap();
        let (left, right) = (
            key_encoded(&mut vm, &[rebuilt]).unwrap(),
            key_encoded(&mut vm, &[bob_public]).unwrap(),
        );
        assert_eq!(read(&mut vm, left), read(&mut vm, right));
        assert_eq!(read(&mut vm, left).len(), 91, "P-256 SubjectPublicKeyInfo");

        let secret = |vm: &mut Vm, private: JValue, public: JValue| {
            let name = vm.alloc_string("ECDH");
            let agreement = agreement_instance(vm, &[name]).unwrap();
            agreement_init(vm, &[agreement, private]).unwrap();
            agreement_phase(vm, &[agreement, public, JValue::Int(1)]).unwrap();
            let value = agreement_secret(vm, &[agreement]).unwrap();
            bytes(vm, value).unwrap()
        };
        let one = secret(&mut vm, alice_private, rebuilt);
        let two = secret(&mut vm, bob_private, alice_public);
        assert_eq!(one.len(), 32);
        assert_eq!(one, two);

        // An off-curve point is rejected.
        let bad = big_object(&mut vm, BigInt::from(5)).unwrap();
        let point = new_object(&mut vm, EC_POINT);
        two_parts(&mut vm, &[point, bad, bad]).unwrap();
        let spec = new_object(&mut vm, EC_PUBLIC_SPEC);
        two_parts(&mut vm, &[spec, point, params]).unwrap();
        assert!(key_factory_public(&mut vm, &[factory, spec]).is_err());
    }

    #[test]
    fn ecdsa_and_rsa_signatures_verify() {
        let mut vm = vm();
        for (algorithm, size, name) in [
            ("EC", 256, "SHA256withECDSA"),
            ("EC", 256, "SHA256withECDSAinP1363Format"),
            ("RSA", 1024, "SHA256withRSA"),
        ] {
            let (public, private) = key_pair(&mut vm, algorithm, size);
            let name = string(&mut vm, name);
            let signer = signature_instance(&mut vm, &[name]).unwrap();
            signature_init_sign(&mut vm, &[signer, private]).unwrap();
            let message = array(&mut vm, b"GET /api/chapter/1");
            signature_update(&mut vm, &[signer, message]).unwrap();
            let signature = signature_sign(&mut vm, &[signer]).unwrap();
            let verifier = signature_instance(&mut vm, &[name]).unwrap();
            signature_init_verify(&mut vm, &[verifier, public]).unwrap();
            signature_update_range(
                &mut vm,
                &[verifier, message, JValue::Int(0), JValue::Int(18)],
            )
            .unwrap();
            assert_eq!(
                signature_verify(&mut vm, &[verifier, signature]).unwrap(),
                JValue::Int(1)
            );
            signature_init_verify(&mut vm, &[verifier, public]).unwrap();
            signature_update_byte(&mut vm, &[verifier, JValue::Int(7)]).unwrap();
            assert_eq!(
                signature_verify(&mut vm, &[verifier, signature]).unwrap(),
                JValue::Int(0)
            );
        }
        // DER ECDSA output starts with a SEQUENCE.
        let (_, private) = key_pair(&mut vm, "EC", 256);
        let name = string(&mut vm, "SHA256withECDSA");
        let signer = signature_instance(&mut vm, &[name]).unwrap();
        signature_init_sign(&mut vm, &[signer, private]).unwrap();
        let signature = signature_sign(&mut vm, &[signer]).unwrap();
        assert_eq!(read(&mut vm, signature)[0], 0x30);
    }

    #[test]
    fn aes_zero_byte_padding_pads_and_strips_zero_bytes() {
        let mut vm = vm();
        let key = new_object(&mut vm, SECRET_KEY_SPEC);
        let key_bytes = array(&mut vm, &unhex("2b7e151628aed2a6abf7158809cf4f3c"));
        let aes = string(&mut vm, "AES");
        let init = existing(
            &mut vm,
            SECRET_KEY_SPEC,
            "<init>",
            "([BLjava/lang/String;)V",
        )
        .unwrap();
        init(&mut vm, &[key, key_bytes, aes]).unwrap();
        let iv = new_object(&mut vm, "Ljavax/crypto/spec/IvParameterSpec;");
        let iv_bytes = array(&mut vm, &unhex("000102030405060708090a0b0c0d0e0f"));
        let iv_init = existing(
            &mut vm,
            "Ljavax/crypto/spec/IvParameterSpec;",
            "<init>",
            "([B)V",
        )
        .unwrap();
        iv_init(&mut vm, &[iv, iv_bytes]).unwrap();
        let encrypt = cipher(&mut vm, "AES/CBC/ZeroBytePadding", ENCRYPT_MODE, key, iv);
        let sealed = run(&mut vm, encrypt, b"var imgsrcs = 1;!").unwrap();
        assert_eq!(sealed.len(), 32, "17 bytes pad to two blocks");
        let raw = cipher(&mut vm, "AES/CBC/NoPadding", ENCRYPT_MODE, key, iv);
        let mut padded = b"var imgsrcs = 1;!".to_vec();
        padded.resize(32, 0);
        assert_eq!(run(&mut vm, raw, &padded).unwrap(), sealed);
        let decrypt = cipher(&mut vm, "AES/CBC/ZeroBytePadding", DECRYPT_MODE, key, iv);
        assert_eq!(
            run(&mut vm, decrypt, &sealed).unwrap(),
            b"var imgsrcs = 1;!"
        );
        let aligned = cipher(&mut vm, "AES/CBC/ZeroBytePadding", ENCRYPT_MODE, key, iv);
        assert_eq!(run(&mut vm, aligned, &[7; 16]).unwrap().len(), 32);
    }

    #[test]
    fn aes_gcm_opens_a_sixteen_byte_iv_like_emaqis_pages() {
        let mut vm = vm();
        let key = new_object(&mut vm, SECRET_KEY_SPEC);
        let secret: Vec<u8> = (0..32).collect();
        let key_bytes = array(&mut vm, &secret);
        let aes = string(&mut vm, "AES");
        let init = existing(
            &mut vm,
            SECRET_KEY_SPEC,
            "<init>",
            "([BLjava/lang/String;)V",
        )
        .unwrap();
        init(&mut vm, &[key, key_bytes, aes]).unwrap();
        let spec = new_object(&mut vm, "Ljavax/crypto/spec/GCMParameterSpec;");
        let nonce: Vec<u8> = (0..16).collect();
        let nonce = array(&mut vm, &nonce);
        let spec_init = existing(
            &mut vm,
            "Ljavax/crypto/spec/GCMParameterSpec;",
            "<init>",
            "(I[B)V",
        )
        .unwrap();
        spec_init(&mut vm, &[spec, JValue::Int(128), nonce]).unwrap();
        // Python cryptography's AESGCM with the same key and nonce.
        let sealed = unhex(
            "0f09cc1a56c43d47ef93bf0575d044da279302d247ecf337214d39f4e2abc1bbbda9ca7162e184c2542ad62a",
        );
        let decrypt = cipher(&mut vm, "AES/GCM/NoPadding", DECRYPT_MODE, key, spec);
        assert_eq!(
            run(&mut vm, decrypt, &sealed).unwrap(),
            b"hello world, this is a test!"
        );
    }

    #[test]
    fn aes_ctr_matches_nist_vector() {
        // NIST SP 800-38A F.5.1, CTR-AES128.Encrypt, first block.
        let mut vm = vm();
        let key = new_object(&mut vm, SECRET_KEY_SPEC);
        let key_bytes = array(&mut vm, &unhex("2b7e151628aed2a6abf7158809cf4f3c"));
        let aes = string(&mut vm, "AES");
        let init = existing(
            &mut vm,
            SECRET_KEY_SPEC,
            "<init>",
            "([BLjava/lang/String;)V",
        )
        .unwrap();
        init(&mut vm, &[key, key_bytes, aes]).unwrap();
        let iv = new_object(&mut vm, "Ljavax/crypto/spec/IvParameterSpec;");
        let iv_bytes = array(&mut vm, &unhex("f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff"));
        let iv_init = existing(
            &mut vm,
            "Ljavax/crypto/spec/IvParameterSpec;",
            "<init>",
            "([B)V",
        )
        .unwrap();
        iv_init(&mut vm, &[iv, iv_bytes]).unwrap();
        let encrypt = cipher(&mut vm, "AES/CTR/NoPadding", ENCRYPT_MODE, key, iv);
        let sealed = run(
            &mut vm,
            encrypt,
            &unhex("6bc1bee22e409f96e93d7e117393172aae2d"),
        )
        .unwrap();
        assert_eq!(
            &sealed[..16],
            &unhex("874d6191b620e3261bef6864990db6ce")[..]
        );
        assert_eq!(sealed.len(), 18, "CTR keeps a partial final block");
        let decrypt = cipher(&mut vm, "AES/CTR/NoPadding", DECRYPT_MODE, key, iv);
        assert_eq!(
            run(&mut vm, decrypt, &sealed).unwrap(),
            unhex("6bc1bee22e409f96e93d7e117393172aae2d")
        );
        // CBC still goes to dexvm's implementation.
        let cbc = cipher(&mut vm, "AES/CBC/PKCS5Padding", ENCRYPT_MODE, key, iv);
        assert_eq!(run(&mut vm, cbc, b"page").unwrap().len(), 16);
    }

    #[test]
    fn mac_updates_match_a_single_call() {
        let mut vm = vm();
        let name = string(&mut vm, "HmacSHA256");
        let get = existing(
            &mut vm,
            MAC,
            "getInstance",
            "(Ljava/lang/String;)Ljavax/crypto/Mac;",
        )
        .unwrap();
        let mac = get(&mut vm, &[name]).unwrap();
        let key = new_object(&mut vm, SECRET_KEY_SPEC);
        let key_bytes = array(&mut vm, b"key");
        let init = existing(
            &mut vm,
            SECRET_KEY_SPEC,
            "<init>",
            "([BLjava/lang/String;)V",
        )
        .unwrap();
        init(&mut vm, &[key, key_bytes, name]).unwrap();
        mac_init(&mut vm, &[mac, key]).unwrap();
        let whole = array(&mut vm, b"The quick brown fox jumps over the lazy dog");
        let expected = mac_final_input(&mut vm, &[mac, whole]).unwrap();
        let expected = read(&mut vm, expected);
        assert_eq!(
            expected,
            unhex("f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8")
        );
        let start = array(&mut vm, b"The quick brown fox ");
        mac_update(&mut vm, &[mac, start]).unwrap();
        let rest = array(&mut vm, b"xjumps over the lazy do");
        mac_update_range(&mut vm, &[mac, rest, JValue::Int(1), JValue::Int(22)]).unwrap();
        mac_update_byte(&mut vm, &[mac, JValue::Int(b'g' as i32)]).unwrap();
        let split = mac_final(&mut vm, &[mac]).unwrap();
        assert_eq!(read(&mut vm, split), expected);
        assert_eq!(mac_length(&mut vm, &[mac]).unwrap(), JValue::Int(32));
    }

    #[test]
    fn big_integer_sign_magnitude_and_constants() {
        let mut vm = vm();
        let number = new_object(&mut vm, BIG_INTEGER);
        let magnitude = array(&mut vm, &[0xff, 0x01]);
        big_integer_signum_magnitude(&mut vm, &[number, JValue::Int(1), magnitude]).unwrap();
        assert_eq!(big(&mut vm, number).unwrap(), BigInt::from(0xff01));
        big_integer_signum_magnitude(&mut vm, &[number, JValue::Int(-1), magnitude]).unwrap();
        assert_eq!(big(&mut vm, number).unwrap(), BigInt::from(-0xff01));
        assert!(
            big_integer_signum_magnitude(&mut vm, &[number, JValue::Int(0), magnitude]).is_err()
        );
        let class = vm.ensure_class_by_desc(BIG_INTEGER).unwrap();
        let (name, ty) = (vm.intern("ZERO"), vm.intern(BIG_INTEGER));
        let (_, offset) = vm.classes[class as usize].static_fields[&(name, ty)];
        let zero = vm.classes[class as usize].statics[offset as usize];
        assert_eq!(big(&mut vm, zero).unwrap(), BigInt::default());
    }

    #[test]
    fn crypto_failures_are_catchable_security_exceptions() {
        let mut vm = vm();
        let name = string(&mut vm, "RSA/ECB/PKCS1Padding");
        let cipher = cipher_instance(&mut vm, &[name]).unwrap();
        let aes = new_object(&mut vm, SECRET_KEY_SPEC);
        let Err(NatErr::Throw(error)) = cipher_init_key(&mut vm, &[cipher, JValue::Int(1), aes])
        else {
            panic!("an AES key must not initialize RSA");
        };
        let thrown = vm.arena.objects[error as usize].class;
        let general = vm.ensure_class_by_desc(GENERAL_SECURITY).unwrap();
        assert!(vm.is_assignable(thrown, general).unwrap());
        let missing = string(&mut vm, "DSA");
        assert!(matches!(
            key_factory_instance(&mut vm, &[missing]),
            Err(NatErr::Throw(_))
        ));
    }
}
