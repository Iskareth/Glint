//  ThirdPartyNotices.swift — the notices Glint ships with, shown in Settings ›
//  About (M6a lane H).
//
//  Glint links two third-party packages, KeyboardShortcuts (M1) and Sparkle
//  (M7), each pinned at exactly the version `project.yml` names
//  (`ARCHITECTURE.md`'s dependency table). Their licences ask that "the above
//  copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software", so each notice below is
//  the pinned checkout's licence file, whole, with every copyright line —
//  Sparkle's with the external licences it lists (bsdiff, sais-lite,
//  orlp/ed25519, SUSignatureVerifier), since its binary carries that code.
//  `ThirdPartyNoticesTests` holds `all` to `project.yml`'s remote packages,
//  read from the file, each at its `exactVersion` — so a new dependency
//  without its notice, or a bump of a pin without a look at its licence, goes
//  red — and holds Sparkle's text to its `LICENSE` at the pinned revision,
//  word for word.

import Foundation

public struct ThirdPartyNotice: Sendable, Equatable, Identifiable {
    public let name: String
    /// The exact version Glint is built with.
    public let version: String
    /// The licence's name, as About's row says it: as its text names itself,
    /// or `MIT License and others` where one file holds several.
    public let licence: String
    /// The licence as an SPDX expression, for the release's bill of
    /// materials: `MIT`, or `MIT AND BSD-2-Clause AND Zlib` for Sparkle.
    public let spdx: String
    /// The notice, whole: the licence's title, the copyright lines and its
    /// terms.
    public let text: String

    public var id: String { name }

    public init(name: String, version: String, licence: String, spdx: String, text: String) {
        self.name = name
        self.version = version
        self.licence = licence
        self.spdx = spdx
        self.text = text
    }
}

public enum ThirdPartyNotices {
    /// `https://github.com/sindresorhus/KeyboardShortcuts`, its `license` file
    /// at the pinned tag.
    public static let keyboardShortcuts = ThirdPartyNotice(
        name: "KeyboardShortcuts",
        version: "3.1.0",
        licence: "MIT License",
        spdx: "MIT",
        text: """
        MIT License

        Copyright (c) Sindre Sorhus <sindresorhus@gmail.com> (https://sindresorhus.com)

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and \
        associated documentation files (the "Software"), to deal in the Software without restriction, including \
        without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell \
        copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the \
        following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial \
        portions of the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT \
        LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO \
        EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER \
        IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR \
        THE USE OR OTHER DEALINGS IN THE SOFTWARE.
        """
    )

    /// `https://github.com/sparkle-project/Sparkle`, its `LICENSE` at the
    /// pinned tag (2.10.0, revision `eef1a539a373c1f1a320624b1130fc5de7b2e100`),
    /// whole: Sparkle's own MIT terms and the four external licences under
    /// them — bsdiff (BSD-2-Clause), sais-lite (MIT), orlp/ed25519 (zlib) and
    /// SUSignatureVerifier (BSD-2-Clause). Each paragraph is one line here,
    /// where the file wraps at 80 columns, so it reflows in the pane; not a
    /// word differs (`theSparkleNoticeIsItsLicenceWordForWord`).
    public static let sparkle = ThirdPartyNotice(
        name: "Sparkle",
        version: "2.10.0",
        licence: "MIT License and others",
        spdx: "MIT AND BSD-2-Clause AND Zlib",
        text: """
        Copyright (c) 2006-2013 Andy Matuschak.
        Copyright (c) 2009-2013 Elgato Systems GmbH.
        Copyright (c) 2011-2014 Kornel Lesiński.
        Copyright (c) 2015-2017 Mayur Pawashe.
        Copyright (c) 2014 C.W. Betts.
        Copyright (c) 2014 Petroules Corporation.
        Copyright (c) 2014 Big Nerd Ranch.
        All rights reserved.

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
        documentation files (the "Software"), to deal in the Software without restriction, including without limitation \
        the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and \
        to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of \
        the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO \
        THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF \
        CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER \
        DEALINGS IN THE SOFTWARE.

        =================
        EXTERNAL LICENSES
        =================

        bspatch.c and bsdiff.c, from bsdiff 4.3 <http://www.daemonology.net/bsdiff/>:

        Copyright 2003-2005 Colin Percival
        All rights reserved

        Redistribution and use in source and binary forms, with or without modification, are permitted providing that \
        the following conditions are met:
        1. Redistributions of source code must retain the above copyright notice, this list of conditions and the \
        following disclaimer.
        2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the \
        following disclaimer in the documentation and/or other materials provided with the distribution.

        THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT \
        LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.  IN \
        NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL \
        DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR \
        PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT \
        LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN \
        IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

        --

        sais.c and sais.h, from sais-lite (2010/08/07) <https://sites.google.com/site/yuta256/sais>:

        The sais-lite copyright is as follows:

        Copyright (c) 2008-2010 Yuta Mori All Rights Reserved.

        Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated \
        documentation files (the "Software"), to deal in the Software without restriction, including without limitation \
        the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and \
        to permit persons to whom the Software is furnished to do so, subject to the following conditions:

        The above copyright notice and this permission notice shall be included in all copies or substantial portions of \
        the Software.

        THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO \
        THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE \
        AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF \
        CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER \
        DEALINGS IN THE SOFTWARE.

        --

        Portable C implementation of Ed25519, from https://github.com/orlp/ed25519

        Copyright (c) 2015 Orson Peters <orsonpeters@gmail.com>

        This software is provided 'as-is', without any express or implied warranty. In no event will the authors be held \
        liable for any damages arising from the use of this software.

        Permission is granted to anyone to use this software for any purpose, including commercial applications, and to \
        alter it and redistribute it freely, subject to the following restrictions:

        1. The origin of this software must not be misrepresented; you must not claim that you wrote the original \
        software. If you use this software in a product, an acknowledgment in the product documentation would be \
        appreciated but is not required.

        2. Altered source versions must be plainly marked as such, and must not be misrepresented as being the original \
        software.

        3. This notice may not be removed or altered from any source distribution.

        --

        SUSignatureVerifier.m:

        Copyright (c) 2011 Mark Hamlin.

        All rights reserved.

        Redistribution and use in source and binary forms, with or without modification, are permitted providing that \
        the following conditions are met:
        1. Redistributions of source code must retain the above copyright notice, this list of conditions and the \
        following disclaimer.
        2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the \
        following disclaimer in the documentation and/or other materials provided with the distribution.

        THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT \
        LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED.  IN \
        NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL \
        DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR \
        PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT \
        LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN \
        IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
        """
    )

    /// Every notice, in the order About lists them.
    public static let all: [ThirdPartyNotice] = [keyboardShortcuts, sparkle]
}
