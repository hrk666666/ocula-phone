use std::fs::{self, File};
use std::io::Write;
use std::path::{Path, PathBuf};

use vn_core::checksum::blake3_hex;
use vn_core::manifest::{ManifestEntry, PackageManifest};
use vn_core::{extract_package, inspect_package, CoreError};
use zip::write::SimpleFileOptions;
use zip::{AesMode, CompressionMethod, ZipWriter};

const PASSWORD: &str = "test-password-123";

/// 造一个符合设计（明文 manifest + 加密正文 + manifest.json.b3）的测试包。
fn build_package(dir: &Path, game_id: &str, files: &[(&str, &[u8])]) -> PathBuf {
    let entries: Vec<ManifestEntry> = files
        .iter()
        .map(|(path, data)| ManifestEntry {
            path: (*path).to_string(),
            size: data.len() as u64,
            blake3: blake3_hex(data),
        })
        .collect();

    let manifest = PackageManifest {
        schema: 1,
        game_id: game_id.to_string(),
        title: "测试游戏".to_string(),
        version_code: 1,
        min_client_version_code: 0,
        key_id: "k1".to_string(),
        file_list: entries,
    };
    let manifest_bytes = serde_json::to_vec(&manifest).unwrap();
    let manifest_hash = blake3_hex(&manifest_bytes);

    let path = dir.join("game.vpkg");
    let file = File::create(&path).unwrap();
    let mut zw = ZipWriter::new(file);

    let plain = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
    zw.start_file("manifest.json", plain).unwrap();
    zw.write_all(&manifest_bytes).unwrap();
    zw.start_file("manifest.json.b3", plain).unwrap();
    zw.write_all(manifest_hash.as_bytes()).unwrap();

    for (name, data) in files {
        let enc = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .with_aes_encryption(AesMode::Aes256, PASSWORD);
        zw.start_file(*name, enc).unwrap();
        zw.write_all(data).unwrap();
    }
    zw.finish().unwrap();
    path
}

#[test]
fn inspect_reads_plain_manifest_without_password() {
    let tmp = tempfile::tempdir().unwrap();
    let pkg = build_package(
        tmp.path(),
        "demo-game",
        &[
            ("game.txt", b"scene list"),
            ("scn/chunk001.txt", b"hello scenario"),
        ],
    );

    let info = inspect_package(pkg.to_str().unwrap()).unwrap();
    assert_eq!(info.manifest.game_id, "demo-game");
    assert_eq!(info.entry_count, 2);
    assert_eq!(info.manifest.file_list.len(), 2);
    assert!(!info.manifest_blake3.is_empty());
}

#[test]
fn extract_decrypts_and_writes_files() {
    let tmp = tempfile::tempdir().unwrap();
    let pkg = build_package(
        tmp.path(),
        "demo-game",
        &[
            ("game.txt", b"scene list"),
            ("scn/chunk001.txt", b"hello scenario"),
            ("bg/school.img", &[0u8; 5000]),
        ],
    );
    let out = tmp.path().join("out");

    let report = extract_package(
        pkg.to_str().unwrap(),
        out.to_str().unwrap(),
        PASSWORD,
        false,
    )
    .unwrap();

    assert_eq!(report.game_id, "demo-game");
    assert_eq!(report.files_written, 3);
    assert_eq!(report.files_skipped, 0);

    assert_eq!(fs::read(out.join("game.txt")).unwrap(), b"scene list");
    assert_eq!(
        fs::read(out.join("scn/chunk001.txt")).unwrap(),
        b"hello scenario"
    );
    assert_eq!(fs::read(out.join("bg/school.img")).unwrap().len(), 5000);
}

#[test]
fn extract_is_idempotent_when_files_already_match() {
    let tmp = tempfile::tempdir().unwrap();
    let pkg = build_package(tmp.path(), "demo-game", &[("game.txt", b"scene list")]);
    let out = tmp.path().join("out");

    let first = extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), PASSWORD, false).unwrap();
    assert_eq!(first.files_written, 1);

    // 第二次：文件已存在且哈希一致 → 跳过，不重复写。
    let second =
        extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), PASSWORD, false).unwrap();
    assert_eq!(second.files_written, 0);
    assert_eq!(second.files_skipped, 1);
}

#[test]
fn wrong_password_fails() {
    let tmp = tempfile::tempdir().unwrap();
    let pkg = build_package(tmp.path(), "demo-game", &[("game.txt", b"scene list")]);
    let out = tmp.path().join("out");

    let err = extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), "wrong", false)
        .unwrap_err();
    // 错口令要么是 zip 解密失败，要么校验不匹配——两者都算失败。
    match err {
        CoreError::Zip(_) | CoreError::ChecksumMismatch { .. } | CoreError::Io(_) => {}
        other => panic!("unexpected error: {other:?}"),
    }
}

#[test]
fn tampered_manifest_is_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    let pkg = build_package(tmp.path(), "demo-game", &[("game.txt", b"scene list")]);

    // 用 zip 重写：把明文 manifest.json 改掉但保留旧的 .b3。
    let file = File::open(&pkg).unwrap();
    let mut archive = zip::ZipArchive::new(file).unwrap();
    let tampered_path = tmp.path().join("tampered.vpkg");
    let out_file = File::create(&tampered_path).unwrap();
    let mut zw = ZipWriter::new(out_file);
    let plain = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

    for i in 0..archive.len() {
        let is_enc = { archive.by_index_raw(i).unwrap().encrypted() };
        let mut e = if is_enc {
            archive.by_index_decrypt(i, PASSWORD.as_bytes()).unwrap()
        } else {
            archive.by_index(i).unwrap()
        };
        let name = e.name().unwrap().to_string();
        let mut buf = Vec::new();
        std::io::Read::read_to_end(&mut e, &mut buf).unwrap();
        drop(e);
        if name == "manifest.json" {
            buf = b"{\"schema\":1,\"gameId\":\"HACKED\",\"versionCode\":1,\"keyId\":\"k1\",\"fileList\":[{\"path\":\"game.txt\",\"size\":10,\"blake3\":\"00\"}]}".to_vec();
        }
        if name == "manifest.json" || name == "manifest.json.b3" {
            zw.start_file(name, plain).unwrap();
            zw.write_all(&buf).unwrap();
        } else {
            let enc = SimpleFileOptions::default()
                .compression_method(CompressionMethod::Deflated)
                .with_aes_encryption(AesMode::Aes256, PASSWORD);
            zw.start_file(name, enc).unwrap();
            zw.write_all(&buf).unwrap();
        }
    }
    zw.finish().unwrap();

    let err = inspect_package(tampered_path.to_str().unwrap()).unwrap_err();
    assert!(matches!(err, CoreError::ManifestChecksumMismatch));
}

#[test]
fn path_traversal_is_rejected() {
    let tmp = tempfile::tempdir().unwrap();
    // 伪造清单里带 ../ 路径
    let manifest = PackageManifest {
        schema: 1,
        game_id: "evil".into(),
        title: "x".into(),
        version_code: 1,
        min_client_version_code: 0,
        key_id: "k1".into(),
        file_list: vec![ManifestEntry {
            path: "../evil.txt".into(),
            size: 1,
            blake3: blake3_hex(b"x"),
        }],
    };
    let manifest_bytes = serde_json::to_vec(&manifest).unwrap();
    let manifest_hash = blake3_hex(&manifest_bytes);

    let pkg = tmp.path().join("evil.vpkg");
    let f = File::create(&pkg).unwrap();
    let mut zw = ZipWriter::new(f);
    let plain = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
    zw.start_file("manifest.json", plain).unwrap();
    zw.write_all(&manifest_bytes).unwrap();
    zw.start_file("manifest.json.b3", plain).unwrap();
    zw.write_all(manifest_hash.as_bytes()).unwrap();
    zw.finish().unwrap();

    let out = tmp.path().join("out");
    let err = extract_package(pkg.to_str().unwrap(), out.to_str().unwrap(), PASSWORD, false).unwrap_err();
    assert!(matches!(err, CoreError::IllegalPath(_)));
}
