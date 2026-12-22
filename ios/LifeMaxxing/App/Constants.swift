import Foundation

enum Constants {
    // Debug builds (local simulator/device runs) talk to the isolated
    // lifemaxxing-backend-dev stack; Release builds (TestFlight/App Store
    // archives) talk to the real lifemaxxing-backend prod stack. Values
    // below come straight from each stack's `sam deploy` outputs.
#if DEBUG
    // HttpApiUrl output from the `lifemaxxing-backend-dev` stack.
    static let apiBaseURL = URL(string: "https://hjtzfwbg5e.execute-api.us-east-1.amazonaws.com")!

    // CognitoUserPoolId / CognitoUserPoolClientId outputs from the same stack.
    static let cognitoUserPoolId = "us-east-1_zpygmP7TP"
    static let cognitoAppClientId = "k8614jpge8jv1lr2p1bf8966b"
    static let cognitoRegion = "us-east-1"

    // CognitoHostedUIDomain output from the same stack.
    static let cognitoDomain = "lifemaxxing-dev-631269646130.auth.us-east-1.amazoncognito.com"
#else
    // HttpApiUrl output from the `lifemaxxing-backend` stack (sam deploy, us-east-1).
    static let apiBaseURL = URL(string: "https://z27vkxaq18.execute-api.us-east-1.amazonaws.com")!

    // CognitoUserPoolId / CognitoUserPoolClientId outputs from the same stack.
    static let cognitoUserPoolId = "us-east-1_3IeU7GLZe"
    static let cognitoAppClientId = "13lf28ghgb0pv7310d9a87rf3f"
    static let cognitoRegion = "us-east-1"

    // CognitoHostedUIDomain output from the same stack (classic Hosted UI,
    // not Managed Login - see template.yaml's CognitoUserPoolDomain comment
    // for why). No https:// prefix, no trailing slash - Amplify prepends the
    // scheme itself. Matches the AWS account this stack is deployed into;
    // only changes if the stack is ever redeployed into a different account.
    static let cognitoDomain = "lifemaxxing-631269646130.auth.us-east-1.amazoncognito.com"
#endif

    // Custom URL scheme the app owns, used only as the OAuth redirect target
    // for Sign in with Apple / Google. ASWebAuthenticationSession intercepts
    // this directly - it does not need a CFBundleURLTypes entry in
    // Info.plist, and no other app can register this scheme to intercept it
    // since the authorization code is single-use and short-lived either way.
    static let cognitoOAuthRedirectURI = "lifemaxxing://auth/callback"
}
