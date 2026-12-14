# Third-party notices

StoryDock's own code is offered under the license in [LICENSE](LICENSE) (MIT). The components and material below are not owned by the StoryDock project and remain under their own terms.

## 1. Swift package dependencies

Source: `Package.swift` and `Package.resolved`. There is exactly one external dependency.

### BigInt

- Project: https://github.com/attaswift/BigInt
- Version pinned in `Package.resolved`: 5.7.0 (revision `e07e00fa1fd435143a2dcf8b7eec9a7710b2fdfe`)
- Used by: `StoryDockCore` (SRP arithmetic) and the test target
- License: MIT. Text below copied from `LICENSE.md` in the resolved checkout.

```
Copyright (c) 2016-2017 Károly Lőrentey

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

Apple system frameworks (Foundation, SwiftUI, AppKit, Security, CryptoKit) are provided by macOS and are not redistributed by this project.

## 2. Algorithm port: amazon-cognito-identity-js

`Sources/StoryDockCore/SRP.swift` is derived from the SRP-6a computation in `AuthenticationHelper.js` and `CognitoUser.js` of the `amazon-cognito-identity-js` package, and the Cognito request flow in `Sources/StoryDockCore/CognitoClient.swift` follows the same package. The file was translated to Swift and modified. No JavaScript file from that package is included in this repository. The development script `Scripts/srp-vector.js` loads the package from a local `node_modules` folder at run time; the package is not redistributed.

- Package: `amazon-cognito-identity-js`, version 6.3.22 (version used to produce the test vector)
- License: Apache License 2.0
- Copyright: Amazon.com, Inc. or its affiliates (package author: Amazon Web Services)
- License text: [LICENSES/Apache-2.0.txt](LICENSES/Apache-2.0.txt), copied unmodified from the package's `LICENSE.txt`
- Modifications: `SRP.swift` was translated from JavaScript to Swift and modified. The rest of the project remains under the MIT license.
- The package's `NOTICE.txt` also contains notices for the JavaScript BN library (Tom Wu) and JKBigInteger (Jānis Kiršteins).

Content of the package's `NOTICE.txt`:

```
Amazon Cognito Identity Provider SDK for JavaScript
Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.

=========================================================================
==                 JavaScript BN library Notice                        ==
=========================================================================

This product includes software developed by Tom Wu at Stanford University.
http://www-cs-students.stanford.edu/%7Etjw/jsbn/jsbn.js

Copyright (c) 2003-2005  Tom Wu
All Rights Reserved.

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Software, and to
permit persons to whom the Software is furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS-IS" AND WITHOUT WARRANTY OF ANY KIND,
EXPRESS, IMPLIED OR OTHERWISE, INCLUDING WITHOUT LIMITATION, ANY
WARRANTY OF MERCHANTABILITY OR FITNESS FOR A PARTICULAR PURPOSE.

IN NO EVENT SHALL TOM WU BE LIABLE FOR ANY SPECIAL, INCIDENTAL,
INDIRECT OR CONSEQUENTIAL DAMAGES OF ANY KIND, OR ANY DAMAGES WHATSOEVER
RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER OR NOT ADVISED OF
THE POSSIBILITY OF DAMAGE, AND ON ANY THEORY OF LIABILITY, ARISING OUT
OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

In addition, the following condition applies:

All redistributions must retain an intact copy of this copyright notice
and disclaimer.

=========================================================================
==                 JKBigInteger library Notice                        ==
=========================================================================

This product includes the JKBigInteger library licensed under the MIT license.

Copyright (C) 2013 Jānis Kiršteins

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```

The SRP-6a protocol itself (RFC 2945, RFC 5054) is a public specification. The 3072-bit group used by `SRP.swift` is the one defined in RFC 5054.

## 3. Names, identifiers and endpoints of the FABA service

StoryDock authenticates against the same Amazon Cognito user pool and uses the same web service as the official FABA applications; the pool and client identifiers and the service endpoints are values that the official applications use; they are not secrets and are listed here for transparency. StoryDock is not affiliated with FABA.

| Value | Where in this repository | Description |
|---|---|---|
| AWS region `eu-west-3` | `Sources/StoryDockCore/CognitoClient.swift` | Region of the Amazon Cognito user pool |
| Cognito user pool ID | `Sources/StoryDockCore/CognitoClient.swift`, also used as test input in `Tests/StoryDockCoreTests/SRPTests.swift` and `Scripts/srp-vector.js` | Public identifier of the user pool used by the official application |
| Cognito app client ID | `Sources/StoryDockCore/CognitoClient.swift` | Public identifier of the app client (no client secret is used or present) |
| `https://cognito-idp.eu-west-3.amazonaws.com/` | `Sources/StoryDockCore/CognitoClient.swift` | Amazon Cognito Identity Provider endpoint |
| `https://cms.myfaba.com/api/v1/user/audio` | `Sources/StoryDockCore/ServiceAPI.swift`, `Sources/storydock-probe/main.swift` | List of stories for the signed-in account |
| `https://cms.myfaba.com/api/v1/miniature/pair` | `Sources/StoryDockCore/ServiceAPI.swift` | Links a character code to the signed-in account |
| `Authorization` and `X-Faba-Auth` headers, `characterDir`, `audioUrl`, `lastUpdate`, `MKI01`, `CPnn.MKI`, `FABA-BOX` | Various | Field names, header names and on-device file layout used for compatibility |

These identifiers are not credentials of the StoryDock project and do not grant access by themselves; every request requires the user's own account.

## 4. Trademarks

FABA, myFaba and related names, product names and characters are trademarks or copyrighted material of their respective owners. They are used in this repository only to describe compatibility. Test fixtures use only synthetic sample data. Amazon Cognito and AWS are trademarks of Amazon.com, Inc. or its affiliates. Apple, macOS and Keychain are trademarks of Apple Inc.

## 5. Project assets

The StoryDock icon (`branding/storydock-icon.svg`) and the derived files in `Resources/AppIcon.iconset` and `Resources/AppIcon.icns` were created for this project and are not copied from FABA material.
