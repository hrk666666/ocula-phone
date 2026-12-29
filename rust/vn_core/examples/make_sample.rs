//! 生成一个符合设计的测试包（明文 manifest + AES-256 正文）。
//!
//! 用法：`cargo run --example make_sample -- <输出路径> [口令]`
//! 默认口令为 `vn-sample-password`。

use std::fs::File;
use std::io::Write;

use vn_core::checksum::blake3_hex;
use vn_core::manifest::{ManifestEntry, PackageManifest};
use zip::write::SimpleFileOptions;
use zip::{AesMode, CompressionMethod, ZipWriter};

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out_path = args
        .get(1)
        .cloned()
        .unwrap_or_else(|| "sample.vpkg".to_string());
    let password = args
        .get(2)
        .cloned()
        .unwrap_or_else(|| "vn-sample-password".to_string());

    let files: Vec<(&str, Vec<u8>)> = vec![
        ("game.txt", b"scenes=1\nfirst=chunk001\n".to_vec()),
        (
            "scn/chunk001.txt",
            b"# chunk001\nline 1\nline 2\nline 3\n".to_vec(),
        ),
        ("bg/school.img", vec![0x11u8; 4096]),
        ("ch/heroine.img", vec![0x22u8; 2048]),
    ];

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
        game_id: "sample-game".to_string(),
        title: "样例作品".to_string(),
        version_code: 1,
        min_client_version_code: 0,
        key_id: "sample-key".to_string(),
        file_list: entries,
    };
    let manifest_bytes = serde_json::to_vec(&manifest).expect("serialize manifest");
    let manifest_hash = blake3_hex(&manifest_bytes);

    let file = File::create(&out_path).expect("create package");
    let mut zw = ZipWriter::new(file);

    let plain = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);
    zw.start_file("manifest.json", plain).unwrap();
    zw.write_all(&manifest_bytes).unwrap();
    zw.start_file("manifest.json.b3", plain).unwrap();
    zw.write_all(manifest_hash.as_bytes()).unwrap();

    for (name, data) in &files {
        let enc = SimpleFileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .with_aes_encryption(AesMode::Aes256, &password);
        zw.start_file(*name, enc).unwrap();
        zw.write_all(data).unwrap();
    }
    zw.finish().unwrap();
    println!("wrote {out_path}");
}
