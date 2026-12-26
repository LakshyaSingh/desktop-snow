// Signs a release so the app will install it by itself.
//   sign-update new  <key file>                  makes a key, once, and prints its public half
//   sign-update sign <key file> <dmg> <version>  writes <dmg>.sig and prints the public half
// The key file is private: anyone who has it can make updates the app trusts.
import CryptoKit
import Foundation

func stop(_ s: String) -> Never { FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
let a = CommandLine.arguments
guard a.count >= 3 else { stop("usage: sign-update new|sign …") }
let file = URL(fileURLWithPath: a[2])
switch a[1] {
case "new":
    let folder = file.deletingLastPathComponent(), key = Curve25519.Signing.PrivateKey()
    do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) } catch { stop("Couldn't make the folder") }
    // Never replaces a key that's there: the apps already out would refuse the new one.
    let f = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
    guard f >= 0 else { stop("There's already a key there, or it can't be written") }
    let h = FileHandle(fileDescriptor: f, closeOnDealloc: true)
    h.write(Data(key.rawRepresentation.base64EncodedString().utf8))
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard a.count == 5, let s = try? String(contentsOf: file, encoding: .utf8), let raw = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw), let dmg = try? Data(contentsOf: URL(fileURLWithPath: a[3])) else { stop("Couldn't read the key or the disk image") }
    let hash = SHA256.hash(data: dmg).map { String(format: "%02x", $0) }.joined()
    // The same words as Updater.isOurs.
    guard let sig = try? key.signature(for: Data("Desktop Snow \(a[4]) \(hash)".utf8)),
          (try? Data(sig.base64EncodedString().utf8).write(to: URL(fileURLWithPath: a[3] + ".sig"))) != nil else { stop("Couldn't sign") }
    print(key.publicKey.rawRepresentation.base64EncodedString())
default: stop("usage: sign-update new|sign …")
}
