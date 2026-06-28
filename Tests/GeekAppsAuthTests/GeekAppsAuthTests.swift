import XCTest
@testable import GeekAppsAuth

final class GeekAppsAuthTests: XCTestCase {
    func testConfigInit() {
        let issuer = URL(string: "https://auth.example.com")!
        let redirect = URL(string: "myapp://callback")!
        let config = GeekAppsAuthConfig(
            issuer: issuer,
            clientId: "gk_client_test",
            redirectUri: redirect,
            scopes: ["openid", "profile"]
        )
        XCTAssertEqual(config.clientId, "gk_client_test")
        XCTAssertEqual(config.scopes, ["openid", "profile"])
    }

    func testTokenResponseDecoding() throws {
        let json = """
        {
          "access_token": "tok123",
          "token_type": "Bearer",
          "expires_in": 900,
          "scope": "openid profile",
          "refresh_token": "ref456"
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(TokenResponse.self, from: json)
        XCTAssertEqual(decoded.accessToken, "tok123")
        XCTAssertEqual(decoded.refreshToken, "ref456")
        XCTAssertEqual(decoded.expiresIn, 900)
    }

    func testDeviceAuthorizationResponseDecoding() throws {
        let json = """
        {
          "device_code": "dc_abc",
          "user_code": "ABCD-1234",
          "verification_uri": "https://auth.example.com/device",
          "expires_in": 300,
          "interval": 5
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(DeviceAuthorizationResponse.self, from: json)
        XCTAssertEqual(decoded.userCode, "ABCD-1234")
        XCTAssertEqual(decoded.interval, 5)
    }
}
