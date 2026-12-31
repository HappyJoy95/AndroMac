// SPDX-FileCopyrightText: 2026 HappyJoy95
// SPDX-License-Identifier: GPL-3.0-or-later
// Additional terms under GPLv3 section 7: see NOTICE.


import CryptoKit
import Foundation
import Security

// 仅公钥进入应用。使用同一个钥匙串条目签发后续更新，构建时不得重新生成密钥。
let keyID = "io.github.happyjoy95.ashuilink.update-manifest"
let item: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword,
    kSecAttrService as String: keyID,
    kSecAttrAccount as String: "AshuiLink",
]

func requireSuccess(_ status: OSStatus) {
    if status != errSecSuccess {
        FileHandle.standardError.write(Data("钥匙串操作失败，状态码 \(status)\n".utf8))
        exit(1)
    }
}

let args = CommandLine.arguments
guard args.count == 2 else {
    print("swift scripts/ashuilink/sign-manifest.swift --init | --public | /path/to/SHA256SUMS.txt")
    exit(2)
}
let key: Curve25519.Signing.PrivateKey
if args[1] == "--init" {
    key = Curve25519.Signing.PrivateKey()
    var add = item
    add[kSecAttrLabel as String] = "AshuiLink Update Manifest"
    add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    add[kSecValueData as String] = key.rawRepresentation
    requireSuccess(SecItemAdd(add as CFDictionary, nil))
} else {
    var query = item
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    requireSuccess(SecItemCopyMatching(query as CFDictionary, &result))
    key = try Curve25519.Signing.PrivateKey(rawRepresentation: result as! Data)
}
if args[1] == "--init" || args[1] == "--public" {
    print(key.publicKey.rawRepresentation.base64EncodedString())
} else {
    let file = URL(fileURLWithPath: args[1])
    guard file.lastPathComponent == "SHA256SUMS.txt" else { exit(2) }
    let bytes = try Data(contentsOf: file)
    let signature = try key.signature(for: bytes)
    try signature.write(to: file.appendingPathExtension("sig"), options: .atomic)
}
