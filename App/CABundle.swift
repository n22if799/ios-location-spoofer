import Foundation

/// الشهادة الجذر الثابتة للتطبيق — مولدة مرة واحدة عبر .github/workflows/gen-ca.yml
/// (RSA-2048، صالحة 10 سنوات، CN = Location Spoofer CA).
/// التطبيق والنفق يشاركان نفس المفاتيح عبر App Group، فسلسلة MITM متطابقة دائمًا.
enum CABundle {

    static let certPEMB64 = "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0tCk1JSURQVENDQWlXZ0F3SUJBZ0lVQXFmbHlkQ1ZHTGMzU1NaMjdQRVpoaVpMU2lnd0RRWUpLb1pJaHZjTkFRRUwKQlFBd1JqRVpNQmNHQTFVRUNnd1FURzlqWVhScGIyNGdVM0J2YjJabGNqRUxNQWtHQTFVRUJoTUNWVk14SERBYQpCZ05WQkFNTUUweHZZMkYwYVc5dUlGTndiMjltWlhJZ1EwRXdIaGNOTWpZeE1qSXdNRFF3TlRJeVdoY05Nell4Ck1qRTNNRFF3TlRJeVdqQkdNUmt3RndZRFZRUUtEQkJNYjJOaGRHbHZiaUJUY0c5dlptVnlNUXN3Q1FZRFZRUUcKRXdKVlV6RWNNQm9HQTFVRUF3d1RURzlqWVhScGIyNGdVM0J2YjJabGNpQkRRVENDQVNJd0RRWUpLb1pJaHZjTgpBUUVCQlFBRGdnRVBBRENDQVFvQ2dnRUJBTEpZV0R1bVFYTWM3QWZUMUpRRUFLOE5TUjM3KzlrS3psSDR6UDRKCkJDUk9WdURiVFgvNCtFdUY3ZmljQkU5NEUvSTZYUXJEU2xWSXNaU0VjR3FybkQzcDIwYXdEOWRwZFRBcGxtVG4KR0I3RXVBTnNacVJCMUkxdW80aHVWVkhkc1prU1h0d01qTEtDZ0tqcGdNTWlZRVBYdERVYU9yajlwUVJTVFo1cwpnSWQwWWdHUjhlcGNjRloxTm03U29uM0tmV2s1alUzRjVVUWZ1ZGhmVzZCR0ErZFNtaEFBeUpocGt5bGxYeDUvCkJFOXc4QnBCOGIxTm9VR09lMWYxZk15TVFoMlU2c3ZtaGpBSCs4Y0hXTDBXK2p6cDh0VmErNmRzQjFtMFgrK0QKd1kzK1dwN25nUnhaY0x1MWhzYXUzT2hRMHRPbWRSeHBiQUk1ME5idmI2aFUzc2NDQXdFQUFhTWpNQ0V3RHdZRApWUjBUQVFIL0JBVXdBd0VCL3pBT0JnTlZIUThCQWY4RUJBTUNBYVl3RFFZSktvWklodmNOQVFFTEJRQURnZ0VCCkFHYUMwRm5JYk5oWkN5T29wa1dzUkpnQ3piQXltelZMWndSdTZoVGxDZC9Sc1d3dEpZcE9HMHFRL3pyK28rRzUKOEhJZ2JWZjJzbkFpR0EwSFVYUkJSakN2aGtXTWpBbVYrR1JRTHFWR05lQzBpUzJMbkhRRFdVbzdKTDhCaDlYSgpwb3BISTh2ak1sTGM4dU83LzhBbHEvdWpUbzNoRk82STd3UWdvd1ROVDV1aHFsQUhEeE1OMEtkWGovWG1LemZJCm50L2xmclBYclE3cjdORC9DMHBXMThiVjV4ODkwWHp1ZVh3OTh3WFY4VitTa1JJSElseEhnOGQvMkdkM3czd2gKUUdMVDZ5UTlyeUZZV3ZWWXNoZldyV0thTnpsekZMcTd5K0F5Mis3MDhYWTNFeURUcE43dVAveWVUenRWOWJrdApCL1JheTlQQjdjRGlCTU5nblRlMjU0cz0KLS0tLS1FTkQgQ0VSVElGSUNBVEUtLS0tLQo="

    static let keyPEMB64 = "LS0tLS1CRUdJTiBQUklWQVRFIEtFWS0tLS0tCk1JSUV2UUlCQURBTkJna3Foa2lHOXcwQkFRRUZBQVNDQktjd2dnU2pBZ0VBQW9JQkFRQ3lXRmc3cGtGekhPd0gKMDlTVUJBQ3ZEVWtkKy92WkNzNVIrTXorQ1FRa1RsYmcyMDEvK1BoTGhlMzRuQVJQZUJQeU9sMEt3MHBWU0xHVQpoSEJxcTV3OTZkdEdzQS9YYVhVd0taWms1eGdleExnRGJHYWtRZFNOYnFPSWJsVlIzYkdaRWw3Y0RJeXlnb0NvCjZZRERJbUJEMTdRMUdqcTQvYVVFVWsyZWJJQ0hkR0lCa2ZIcVhIQldkVFp1MHFKOXluMXBPWTFOeGVWRUg3blkKWDF1Z1JnUG5VcG9RQU1pWWFaTXBaVjhlZndSUGNQQWFRZkc5VGFGQmpudFg5WHpNakVJZGxPckw1b1l3Qi92SApCMWk5RnZvODZmTFZXdnVuYkFkWnRGL3ZnOEdOL2xxZTU0RWNXWEM3dFliR3J0em9VTkxUcG5VY2FXd0NPZERXCjcyK29WTjdIQWdNQkFBRUNnZ0VBRm93WHY1YlIwSGxZRjljK21XWDJKaXR5VW9HZ2dmeWRQL3pLQWRYbSthWVQKMHNLM0JoWldZY254WDR4dCtSUVB4WUIrY2RWbHlPbHpWZmoyYzIzMXgxZ1ErbHRZN1YxdVRPUDlHUTJrWFlOMgpWaXgydjQ1NURsWnVBMW9ibkVtQVlmOVNFZFRlVnRVcjZlNzNjZlFmSW9TYlNsbGlFakF6RkJ4SnB0MUYxSm42Cm43bzJNTlByOU4xVmNyVFM4K1JHdkovK05FY1ZKUU1nSEZud3dzMjhtSVRFN0RVRk9VNEdVZjZUWDNScnhwMGsKaDZ2NnFKWjdrZXFuNGZPWHhBbTlKY09SSUpEaVl2NElSblgrbWd3eERnaDNkdk1RQkVQbE1vWm1ENHdESmZJZQpzeFlKc3M1YVdoZGNQTTZQakYyTERmc3NGRFRZbzJkRDVVdXNvQml1VFFLQmdRRFlZMTlJUmpmSVFxQnEwL2h3ClpkazNWbVZZSnlPdUFNZXIzWHlDQTVMRkx5VDBRYnpCZVFORGVxbm1rTjZRTVJER1hCSnU1Z2l0dFRzenFVYjcKMGx1eGNCbEFybzJ0UzY5emwwRmw1dlA1UUxNa0s0YVBsclp1K2ZhVnpRd3dYUjRkeFJQZW1xWjkxZXBBZkFBQQo2SlN0QjJRMFdEUXBJUXFScmFRVXNoQjBGUUtCZ1FEUy9pZWFtOEJIR09lbUJGdStUSTIzN3U4L2dqUmMzTG03Cmw4djNrek1HSzE0b2lIeGZDK1ZQbXM2RjhrQVgwOExVVFZFNXNIa3RyME5qdCtlLytSUEhUZGxoS1hGcGZ0SFQKbzE0SjhrWndvRGR3MUtzSlFzZis2TWlaMi9VQkhpeThMQ2txVWgyU0dSTzc4WlRSUDd4cHFjVTFwYXNYMVBlMwpCcFE2cW5keWF3S0JnQnNEM1FOeThNZnB1WWxjeVdtTzdaMkJCY29KcU9TeWFEdEd2YUtsdTQ4dW9aaDFGSkc2Ci8vTk92eU52OXJsZHh0QmM4bGd5RStkTDl3WXVIaFNXWUtnNGJJNnN2RGRrZVpVZXp5VmZ2aG5pUC90R0M5aWwKWWtWY283SjBGUTk4c0tQYTFPNDN0STJGUldlams0U0poUFpOTSs5dEM2WU8zL2pzQ3M0aXBQYzVBb0dBTHVxLwpDYjBxZzJUQlZnUlFGai9WbjVuczczVlhpWEszaGtSWjRhS0V6UkZscmFPejdEcXI4Z2lkZGVHSmFRTDRwdGJPCmdnS0EzNnpDVW5FNWdsR3ptVFR4YW82Wm5uakoxY0xWRFdjblRMSUR3ZjQ0VGlYZ2JRbDhXZUkwVjl4SzNFa0IKbWx5S0lNdWN2TVVhYjNFNXgxRXQvaURwcTdINnAyTTZJTlY1SENNQ2dZRUFzZWNRUG1UenFwa2U3VXZtcXFSaQovSkdjNWRvbUNmcURaVlplUWo3Y0YxTTh6elRXcEdEaFhOVEMxeFBkNG5QUi9PaEhWUlFRU2FrdUVWdGgzcnZECnVBME9YZHh3czFyTGQ3ckg2MnQzbDJsUitWTUp6c1lRK0t6Nld1VFE2V0JOUHd3VkU5U1VUSW85TGl6aDRYM0wKZlA2UU1CbWNhWVJ3cW9wMlZhTjhCdFk9Ci0tLS0tRU5EIFBSSVZBVEUgS0VZLS0tLS0K"

    static let certDERB64 = "MIIDPTCCAiWgAwIBAgIUAqflydCVGLc3SSZ27PEZhiZLSigwDQYJKoZIhvcNAQELBQAwRjEZMBcGA1UECgwQTG9jYXRpb24gU3Bvb2ZlcjELMAkGA1UEBhMCVVMxHDAaBgNVBAMME0xvY2F0aW9uIFNwb29mZXIgQ0EwHhcNMjYxMjIwMDQwNTIyWhcNMzYxMjE3MDQwNTIyWjBGMRkwFwYDVQQKDBBMb2NhdGlvbiBTcG9vZmVyMQswCQYDVQQGEwJVUzEcMBoGA1UEAwwTTG9jYXRpb24gU3Bvb2ZlciBDQTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALJYWDumQXMc7AfT1JQEAK8NSR37+9kKzlH4zP4JBCROVuDbTX/4+EuF7ficBE94E/I6XQrDSlVIsZSEcGqrnD3p20awD9dpdTAplmTnGB7EuANsZqRB1I1uo4huVVHdsZkSXtwMjLKCgKjpgMMiYEPXtDUaOrj9pQRSTZ5sgId0YgGR8epccFZ1Nm7Son3KfWk5jU3F5UQfudhfW6BGA+dSmhAAyJhpkyllXx5/BE9w8BpB8b1NoUGOe1f1fMyMQh2U6svmhjAH+8cHWL0W+jzp8tVa+6dsB1m0X++DwY3+Wp7ngRxZcLu1hsau3OhQ0tOmdRxpbAI50Nbvb6hU3scCAwEAAaMjMCEwDwYDVR0TAQH/BAUwAwEB/zAOBgNVHQ8BAf8EBAMCAaYwDQYJKoZIhvcNAQELBQADggEBAGaC0FnIbNhZCyOopkWsRJgCzbAymzVLZwRu6hTlCd/RsWwtJYpOG0qQ/zr+o+G58HIgbVf2snAiGA0HUXRBRjCvhkWMjAmV+GRQLqVGNeC0iS2LnHQDWUo7JL8Bh9XJpopHI8vjMlLc8uO7/8Alq/ujTo3hFO6I7wQgowTNT5uhqlAHDxMN0KdXj/XmKzfInt/lfrPXrQ7r7ND/C0pW18bV5x890XzueXw98wXV8V+SkRIHIlxHg8d/2Gd3w3whQGLT6yQ9ryFYWvVYshfWrWKaNzlzFLq7y+Ay2+708XY3EyDTpN7uP/yeTztV9bktB/Ray9PB7cDiBMNgnTe254s="

    static var certPEM: String? {
        guard let data = Data(base64Encoded: certPEMB64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static var keyPEM: String? {
        guard let data = Data(base64Encoded: keyPEMB64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static var certDER: Data? {
        Data(base64Encoded: certDERB64)
    }

    /// يكتب الشهادة الثابتة إلى App Group كي يستخدمها النفق (نفس المفاتيح دائمًا).
    @discardableResult
    static func ensureSharedCA() -> Bool {
        guard let certPEM = certPEM, let keyPEM = keyPEM,
              let defaults = UserDefaults(suiteName: "group.dev.duti.location-spoofer") else {
            return false
        }
        defaults.set(certPEM, forKey: "LOCATIONSPOOFER_CA_Certificate")
        defaults.set(keyPEM, forKey: "LOCATIONSPOOFER_CA_PrivateKey")
        defaults.synchronize()
        return true
    }

    /// يبني ملف تعريف .mobileconfig جاهزًا للتثبيت (بدون VPN وبدون Safari).
    static func makeMobileConfig() -> URL? {
        // الشهادة تُدرج كنص base64 مباشرة. عطل سابق: كان يتم تحويلها إلى Data
        // وطباعتها في XML — وSwift يطبع Data كنص "N bytes" بدل محتواها،
        // فيصل ملف التعريف بحقل شهادة نصي ("1112 bytes") ويرفضه iOS.
        guard let der = Data(base64Encoded: certDERB64),
              der.count > 500, der.first == 0x30 else {
            return nil
        }
        let uuid1 = UUID().uuidString
        let uuid2 = UUID().uuidString
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>PayloadContent</key>
            <array>
                <dict>
                    <key>PayloadCertificateFileName</key>
                    <string>LocationSpoofer-CA.cer</string>
                    <key>PayloadContent</key>
                    <data>\(certDERB64)</data>
                    <key>PayloadDescription</key>
                    <string>Root CA used by Location Spoofer for location spoofing</string>
                    <key>PayloadDisplayName</key>
                    <string>Location Spoofer CA</string>
                    <key>PayloadIdentifier</key>
                    <string>dev.duti.location-spoofer.ca</string>
                    <key>PayloadOrganization</key>
                    <string>Location Spoofer</string>
                    <key>PayloadRemovalDisallowed</key>
                    <false/>
                    <key>PayloadType</key>
                    <string>com.apple.security.root</string>
                    <key>PayloadUUID</key>
                    <string>\(uuid1)</string>
                    <key>PayloadVersion</key>
                    <integer>1</integer>
                </dict>
            </array>
            <key>PayloadDescription</key>
            <string>Root CA used by Location Spoofer for location spoofing</string>
            <key>PayloadDisplayName</key>
            <string>Location Spoofer CA</string>
            <key>PayloadIdentifier</key>
            <string>dev.duti.location-spoofer.ca-profile</string>
            <key>PayloadOrganization</key>
            <string>Location Spoofer</string>
            <key>PayloadRemovalDisallowed</key>
            <false/>
            <key>PayloadType</key>
            <string>Configuration</string>
            <key>PayloadUUID</key>
            <string>\(uuid2)</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
        </dict>
        </plist>
        """
        // تحقق صارم قبل المشاركة: يجب أن يُقرأ الملف كـ plist صالح
        // وأن حقل الشهادة يُفك إلى نفس بيانات DER المضمّنة.
        guard let xmlData = xml.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: xmlData, format: nil) as? [String: Any],
              let payloads = plist["PayloadContent"] as? [[String: Any]],
              let certPayload = payloads.first(where: { ($0["PayloadType"] as? String) == "com.apple.security.root" }),
              let certOut = certPayload["PayloadContent"] as? Data,
              certOut == der else {
            return nil
        }
        // اكتب الملف في مجلد Documents ليظهر دائمًا في تطبيق Files
        // (On My iPhone > Location Spoofer) — tmp يعتمد على ورقة المشاركة وقد يُمسح.
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        try? fm.createDirectory(at: docs, withIntermediateDirectories: true)
        let url = docs.appendingPathComponent("LocationSpoofer-CA.mobileconfig")
        do {
            try xml.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
