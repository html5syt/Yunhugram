//! 以密码加密导出内容；文件不包含口令或未加密的分类数据。
use crate::network::{CoreError, Result};
use base64::{Engine as _, engine::general_purpose::STANDARD};
use ring::{
    aead, pbkdf2,
    rand::{SecureRandom, SystemRandom},
};
use std::num::NonZeroU32;

const PREFIX: &str = "YUNHUGRAM-BACKUP/1\n";
const SALT: usize = 16;
const HEADER: usize = SALT + aead::NONCE_LEN;
const ROUNDS: NonZeroU32 = NonZeroU32::new(600_000).unwrap();
const MAX_DATA_SIZE: usize = 16 * 1024 * 1024;

fn key(password: &str, salt: &[u8]) -> Result<aead::LessSafeKey> {
    let mut bytes = [0; 32];
    pbkdf2::derive(
        pbkdf2::PBKDF2_HMAC_SHA256,
        ROUNDS,
        salt,
        password.as_bytes(),
        &mut bytes,
    );
    let key = aead::UnboundKey::new(&aead::AES_256_GCM, &bytes).map_err(|_| encryption_error())?;
    Ok(aead::LessSafeKey::new(key))
}

fn encryption_error() -> CoreError {
    CoreError::new("backupEncryption", "无法加密备份，请重试")
}

fn invalid_backup() -> CoreError {
    CoreError::new("backupInvalid", "备份格式不受支持，或文件已损坏")
}

fn password_checked(password: &str) -> Result<()> {
    if password.is_empty() || password.len() > 512 {
        return Err(CoreError::new("backupPassword", "请输入有效的备份密码"));
    }
    Ok(())
}

pub fn seal(password: &str, payload: &[u8]) -> Result<String> {
    password_checked(password)?;
    if payload.len() > MAX_DATA_SIZE {
        return Err(CoreError::new(
            "backupSize",
            "备份内容过大，请减少导出的数据",
        ));
    }
    let mut header = [0; HEADER];
    SystemRandom::new()
        .fill(&mut header)
        .map_err(|_| encryption_error())?;
    let mut ciphertext = payload.to_vec();
    key(password, &header[..SALT])?
        .seal_in_place_append_tag(
            nonce(&header),
            aead::Aad::from(PREFIX.as_bytes()),
            &mut ciphertext,
        )
        .map_err(|_| encryption_error())?;
    let mut file = Vec::with_capacity(HEADER + ciphertext.len());
    file.extend_from_slice(&header);
    file.append(&mut ciphertext);
    Ok(format!("{PREFIX}{}", STANDARD.encode(file)))
}

pub fn open(password: &str, file: &str) -> Result<String> {
    password_checked(password)?;
    let data = file.strip_prefix(PREFIX).ok_or_else(invalid_backup)?;
    let overhead = HEADER + aead::AES_256_GCM.tag_len();
    if data.len() > (MAX_DATA_SIZE + overhead).div_ceil(3) * 4 {
        return Err(invalid_backup());
    }
    let mut bytes = STANDARD.decode(data).map_err(|_| invalid_backup())?;
    if !(overhead..=MAX_DATA_SIZE + overhead).contains(&bytes.len()) {
        return Err(invalid_backup());
    }
    let (header, ciphertext) = bytes.split_at_mut(HEADER);
    let plaintext = key(password, &header[..SALT])?
        .open_in_place(
            nonce(header),
            aead::Aad::from(PREFIX.as_bytes()),
            ciphertext,
        )
        .map_err(|_| CoreError::new("backupPassword", "密码不正确，或备份已损坏"))?;
    String::from_utf8(plaintext.to_vec()).map_err(|_| invalid_backup())
}

fn nonce(header: &[u8]) -> aead::Nonce {
    aead::Nonce::assume_unique_for_key(header[SALT..HEADER].try_into().expect("nonce length"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_authenticates_and_encrypts_the_complete_payload() {
        let archive = seal("sample-password", "应用备份".as_bytes()).unwrap();
        assert!(!archive.contains("应用备份"));
        assert_eq!(open("sample-password", &archive).unwrap(), "应用备份");
        assert!(open("wrong-password", &archive).is_err());
        let mut bytes = STANDARD
            .decode(archive.strip_prefix(PREFIX).unwrap())
            .unwrap();
        *bytes.last_mut().unwrap() ^= 1;
        assert!(
            open(
                "sample-password",
                &format!("{PREFIX}{}", STANDARD.encode(bytes))
            )
            .is_err()
        );
    }
}
