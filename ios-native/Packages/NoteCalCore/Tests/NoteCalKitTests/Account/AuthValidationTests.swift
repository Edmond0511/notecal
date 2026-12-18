import Testing
@testable import NoteCalKit

struct AuthValidationTests {
    @Test(arguments: [("1234567", "At least 8 characters."), ("12345678", nil), ("😀😀😀😀", nil)] as [(String, String?)])
    func password(value: String, message: String?) {
        #expect(AuthValidation.validatePassword(value) == ValidationResult(valid: message == nil, message: message))
    }

    @Test(arguments: [
        (" ", false, nil), ("edmond", false, "Looks like that email is missing an @."), ("a@b", false, "Enter a valid email."),
        ("a b@c.d", false, "Enter a valid email."), ("a@b@c.d", false, "Enter a valid email."), (" a@b.co\n", true, nil),
    ] as [(String, Bool, String?)])
    func email(value: String, valid: Bool, message: String?) {
        #expect(AuthValidation.validateEmail(value) == ValidationResult(valid: valid, message: message))
    }

    @Test(arguments: [
        ("edmond.yang@gmail.com", "Edmond Yang"), ("Ed_yang+work@notecal.app", "Ed Yang"), ("x@y.z", "X"), ("", "There"),
        ("+tag@y.z", "There"), ("a--b.2c@y.z", "A B 2c"), ("o'neil@y.z", "O'Neil"), ("josé.élan@y.z", "José éLan"),
    ])
    func displayName(email: String, name: String) {
        #expect(AuthValidation.deriveDisplayName(email) == name)
    }

    @Test(arguments: [(" edmond@gmail.com ", "e*****@gmail.com"), ("a@b.c", "a*@b.c"), ("@b.c", "@b.c"), ("none", "none")])
    func mask(email: String, masked: String) {
        #expect(AuthValidation.maskEmail(email) == masked)
    }

    @Test(arguments: [
        (true, [.apple, .google], .google), (true, [.email, .apple], .apple), (true, [.email], nil), (false, [.google], nil),
    ] as [(Bool, [AuthProvider], AuthProvider?)])
    func oauthRedirect(exists: Bool, providers: [AuthProvider], expected: AuthProvider?) {
        #expect(PrecheckResult(exists: exists, providers: providers).oauthRedirectProvider == expected)
    }
}
