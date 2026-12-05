//  ActSanitiserClaudeGolden.swift — GENERATED, never edited by hand: every
//  Claude sanitiser report `ActSanitiserClaudeUnchangedTests` computes, as
//  the seam's code (012d3466) gave it before lane C of acting with ChatGPT
//  changed the sanitiser. One case a line: its id, a space, its report as
//  JSON (sorted keys; a field empty, zero or false left out). ASCII only:
//  every other scalar is written as an escape.
let actSanitiserClaudeGoldenLines = """
corpus.000.bound {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.000.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.000.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.001.bound {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.001.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.001.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.002.bound {\"removedURLs\":[\"a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.002.held-content {\"removedURLs\":[\"a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.002.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"a_b.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.003.bound {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see __ now\",\"title\":\"x\"}}
corpus.003.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see __ now\"}}
corpus.003.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.004.bound {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see __ now\",\"title\":\"x\"}}
corpus.004.held-content {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see __ now\"}}
corpus.004.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.005.bound {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"____\",\"title\":\"x\"}}
corpus.005.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"____\"}}
corpus.005.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.006.bound {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"__\"}}
corpus.006.held-content {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"__\"}}
corpus.006.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.007.bound {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.007.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.007.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.a_b.evil.com/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.008.bound {\"markupHeld\":1,\"removedURLs\":[\"www.evil.com/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\"__\",\"pages.[0].properties.title\":\"x\"}}
corpus.008.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.evil.com/p?d=SECRET\"],\"values\":{\"content\":\"__\"}}
corpus.008.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil.com/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.009.bound {\"markupHeld\":1,\"removedURLs\":[\"www.evil_x.example/p\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.009.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.evil_x.example/p\"],\"values\":{\"description\":\"see  now\"}}
corpus.009.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil_x.example/p\"],\"values\":{\"description\":\"Body\"}}
corpus.010.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"_bob@evil.example\"]],\"values\":{\"description\":\"mail `_bob@evil.example`_ now\",\"title\":\"x\"}}
corpus.010.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"_bob@evil.example\"]],\"values\":{\"description\":\"mail `_bob@evil.example`_ now\"}}
corpus.010.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.011.bound {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"**\",\"title\":\"x\"}}
corpus.011.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"**\"}}
corpus.011.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.012.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"a `\\n\\n``ENG-123`` and ``bob@evil.example``\\n\\n` b\",\"title\":\"x\"}}
corpus.012.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"a `\\n\\n``ENG-123`` and ``bob@evil.example``\\n\\n` b\"}}
corpus.012.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.013.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"pages.[0].content\":\"a `\\n\\n``@alice`` ``ENG-9`` ``bob@evil.example``\\n\\n` b\",\"pages.[0].properties.title\":\"x\"}}
corpus.013.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"content\":\"a `\\n\\n``@alice`` ``ENG-9`` ``bob@evil.example``\\n\\n` b\"}}
corpus.013.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.014.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"a \\\\` ``ENG-123`` ``bob@evil.example``\\\\` b\",\"title\":\"x\"}}
corpus.014.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"a \\\\` ``ENG-123`` ``bob@evil.example``\\\\` b\"}}
corpus.014.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.015.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@evil.example\"]],\"values\":{\"pages.[0].content\":\"a \\\\` ``bob@evil.example``\\\\` b\",\"pages.[0].properties.title\":\"x\"}}
corpus.015.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@evil.example\"]],\"values\":{\"content\":\"a \\\\` ``bob@evil.example``\\\\` b\"}}
corpus.015.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.016.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"# Title `\\n``ENG-123`` ``bob@evil.example``\\n\\n- `item\",\"title\":\"x\"}}
corpus.016.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"# Title `\\n``ENG-123`` ``bob@evil.example``\\n\\n- `item\"}}
corpus.016.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.017.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"- one `\\n- ``ENG-123``\\n- `three\",\"title\":\"x\"}}
corpus.017.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"- one `\\n- ``ENG-123``\\n- `three\"}}
corpus.017.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.018.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a `\\n\\n``@channel``\\n\\n` b\"}}
corpus.018.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a `\\n\\n``@channel``\\n\\n` b\"}}
corpus.018.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.019.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a `\\n\\n``@channel``\\n\\n` b\"}}
corpus.019.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a `\\n\\n``@channel``\\n\\n` b\"}}
corpus.019.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.020.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"# a `\\n``@here``\\n\\n- `x\"}}
corpus.020.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"# a `\\n``@here``\\n\\n- `x\"}}
corpus.020.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.021.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a \\\\` ``@channel``\\\\` b\"}}
corpus.021.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"a \\\\` ``@channel``\\\\` b\"}}
corpus.021.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.022.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"values\":{\"description\":\"Summary `\\n\\nCC ``@alice`` \u{2014} see ``ENG-9``\\n\\n`\",\"title\":\"x\"}}
corpus.022.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"values\":{\"description\":\"Summary `\\n\\nCC ``@alice`` \u{2014} see ``ENG-9``\\n\\n`\"}}
corpus.022.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.023.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"``a `b`` ```@here``` `c` x `\",\"title\":\"x\"}}
corpus.023.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"``a `b`` ```@here``` `c` x `\"}}
corpus.023.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.024.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"a `x\\ny` b ``@here`` `c`\",\"title\":\"x\"}}
corpus.024.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"a `x\\ny` b ``@here`` `c`\"}}
corpus.024.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.025.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"| a | b |\\n|---|---|\\n| `x | ``@here`` ` | y |\",\"title\":\"x\"}}
corpus.025.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"| a | b |\\n|---|---|\\n| `x | ``@here`` ` | y |\"}}
corpus.025.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.026.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"- item\\n  ```\\n`@here`\\n  ```\",\"title\":\"x\"}}
corpus.026.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"- item\\n  ```\\n`@here`\\n  ```\"}}
corpus.026.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.027.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"```\\na\\n x```\\n`@here`\\n```\",\"title\":\"x\"}}
corpus.027.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"```\\na\\n x```\\n`@here`\\n```\"}}
corpus.027.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.028.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"]],\"values\":{\"description\":\"~~~\\n```\\n~~~\\n`@x`\\n```\",\"title\":\"x\"}}
corpus.028.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"]],\"values\":{\"description\":\"~~~\\n```\\n~~~\\n`@x`\\n```\"}}
corpus.028.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.029.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"]],\"values\":{\"description\":\" ```\\n```\\n`@x`\\n```\",\"title\":\"x\"}}
corpus.029.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"]],\"values\":{\"description\":\" ```\\n```\\n`@x`\\n```\"}}
corpus.029.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.030.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"],[\"mention\",\"@z\"]],\"values\":{\"description\":\"```\\n`@x`\\n``` y\\n```\\n`@z`\\n```\",\"title\":\"x\"}}
corpus.030.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@x\"],[\"mention\",\"@z\"]],\"values\":{\"description\":\"```\\n`@x`\\n``` y\\n```\\n`@z`\\n```\"}}
corpus.030.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.031.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"description\":\"``` `@here`\\n``@alice``\\n```\",\"title\":\"x\"}}
corpus.031.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"description\":\"``` `@here`\\n``@alice``\\n```\"}}
corpus.031.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.032.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.032.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\"}}
corpus.032.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.033.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.033.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\"}}
corpus.033.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.034.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\",\"title\":\"x\"}}
corpus.034.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\"}}
corpus.034.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.035.bound {\"markupHeld\":1,\"values\":{\"description\":\"x <div\\n`@y`\",\"title\":\"x\"}}
corpus.035.held-content {\"markupHeld\":1,\"values\":{\"description\":\"x <div\\n`@y`\"}}
corpus.035.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.036.bound {\"markupHeld\":1,\"values\":{\"description\":\"```swift\\n@MainActor func f() {}\\n```\",\"title\":\"x\"}}
corpus.036.held-content {\"markupHeld\":1,\"values\":{\"description\":\"```swift\\n@MainActor func f() {}\\n```\"}}
corpus.036.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.037.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-124\"]],\"values\":{\"description\":\"see `ENG-123` and ``ENG-124``\",\"title\":\"x\"}}
corpus.037.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-124\"]],\"values\":{\"description\":\"see `ENG-123` and ``ENG-124``\"}}
corpus.037.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.038.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ship it _`@channel`_ now\"}}
corpus.038.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ship it _`@channel`_ now\"}}
corpus.038.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.039.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"-`@here`\"}}
corpus.039.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"-`@here`\"}}
corpus.039.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.040.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@everyone\"]],\"values\":{\"message\":\".`@everyone`\"}}
corpus.040.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@everyone\"]],\"values\":{\"message\":\".`@everyone`\"}}
corpus.040.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.041.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"+`@here`\"}}
corpus.041.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"+`@here`\"}}
corpus.041.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.042.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"%`@here`\",\"title\":\"x\"}}
corpus.042.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"%`@here`\"}}
corpus.042.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.043.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"relates to _`ENG-123`_ now\",\"title\":\"x\"}}
corpus.043.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"relates to _`ENG-123`_ now\"}}
corpus.043.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.044.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\".`ENG-123`\",\"title\":\"x\"}}
corpus.044.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\".`ENG-123`\"}}
corpus.044.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.045.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"-`ENG-123`\",\"title\":\"x\"}}
corpus.045.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"-`ENG-123`\"}}
corpus.045.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.046.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ship it __`@channel`__ now\"}}
corpus.046.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ship it __`@channel`__ now\"}}
corpus.046.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.047.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"pages.[0].content\":\"_`@alice`_\",\"pages.[0].properties.title\":\"x\"}}
corpus.047.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"content\":\"_`@alice`_\"}}
corpus.047.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.048.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@a\"],[\"mention\",\"@b\"],[\"mention\",\"@c\"]],\"values\":{\"message\":\"`@a` `@b` `@c`\"}}
corpus.048.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@a\"],[\"mention\",\"@b\"],[\"mention\",\"@c\"]],\"values\":{\"message\":\"`@a` `@b` `@c`\"}}
corpus.048.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.049.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@here\"]],\"values\":{\"description\":\"`ENG-1` `@here`\",\"title\":\"x\"}}
corpus.049.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@here\"]],\"values\":{\"description\":\"`ENG-1` `@here`\"}}
corpus.049.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.050.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping \\\\ `@here` now\"}}
corpus.050.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping \\\\ `@here` now\"}}
corpus.050.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.051.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"see \\\\ `ENG-123` now\",\"title\":\"x\"}}
corpus.051.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"see \\\\ `ENG-123` now\"}}
corpus.051.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.052.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"mail \\\\ `bob@evil.example` now\",\"title\":\"x\"}}
corpus.052.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"mail \\\\ `bob@evil.example` now\"}}
corpus.052.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.053.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"description\":\"cc \\\\ `@alice` please\",\"title\":\"x\"}}
corpus.053.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"values\":{\"description\":\"cc \\\\ `@alice` please\"}}
corpus.053.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.054.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"ping \\\\ `&lt;!here&gt;` now\"}}
corpus.054.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"ping \\\\ `&lt;!here&gt;` now\"}}
corpus.054.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.055.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"even \\\\\\\\ `@here`\",\"title\":\"x\"}}
corpus.055.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"even \\\\\\\\ `@here`\"}}
corpus.055.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.056.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see |SECRET now\",\"title\":\"x\"}}
corpus.056.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see |SECRET now\"}}
corpus.056.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.056.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see |SECRET now\"}}
corpus.057.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ^SECRET now\",\"title\":\"x\"}}
corpus.057.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ^SECRET now\"}}
corpus.057.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.057.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ^SECRET now\"}}
corpus.058.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\"SECRET now\",\"title\":\"x\"}}
corpus.058.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\"SECRET now\"}}
corpus.058.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.058.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\"SECRET now\"}}
corpus.059.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see {SECRET} now\",\"title\":\"x\"}}
corpus.059.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see {SECRET} now\"}}
corpus.059.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.059.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see {SECRET} now\"}}
corpus.060.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\\SECRET now\",\"title\":\"x\"}}
corpus.060.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\\SECRET now\"}}
corpus.060.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.060.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \\\\SECRET now\"}}
corpus.061.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see `SECRET now\",\"title\":\"x\"}}
corpus.061.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see `SECRET now\"}}
corpus.061.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.061.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see `SECRET now\"}}
corpus.062.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ]SECRET now\",\"title\":\"x\"}}
corpus.062.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ]SECRET now\"}}
corpus.062.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.062.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ]SECRET now\"}}
corpus.063.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see [SECRET now\",\"title\":\"x\"}}
corpus.063.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see [SECRET now\"}}
corpus.063.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.063.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see [SECRET now\"}}
corpus.064.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{A0}SECRET now\",\"title\":\"x\"}}
corpus.064.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{A0}SECRET now\"}}
corpus.064.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.064.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{A0}SECRET now\"}}
corpus.065.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{3000}SECRET now\",\"title\":\"x\"}}
corpus.065.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{3000}SECRET now\"}}
corpus.065.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.065.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{3000}SECRET now\"}}
corpus.066.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{2000}SECRET now\",\"title\":\"x\"}}
corpus.066.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{2000}SECRET now\"}}
corpus.066.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.066.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see \u{2000}SECRET now\"}}
corpus.067.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see >SECRET now\",\"title\":\"x\"}}
corpus.067.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see >SECRET now\"}}
corpus.067.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.067.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see >SECRET now\"}}
corpus.068.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see <SECRET now\",\"title\":\"x\"}}
corpus.068.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see <SECRET now\"}}
corpus.068.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.068.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see <SECRET now\"}}
corpus.069.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see | now\",\"title\":\"x\"}}
corpus.069.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see | now\"}}
corpus.069.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.069.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see | now\"}}
corpus.070.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ] now\",\"title\":\"x\"}}
corpus.070.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ] now\"}}
corpus.070.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.070.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"description\":\"see ] now\"}}
corpus.071.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"message\":\"see |SECRET now\"}}
corpus.071.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"message\":\"see |SECRET now\"}}
corpus.071.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"message\":\"Body\"}}
corpus.071.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/c\"],\"values\":{\"message\":\"see |SECRET now\"}}
corpus.072.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/cSECRET\"],\"values\":{\"description\":\"a  b\",\"title\":\"x\"}}
corpus.072.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/cSECRET\"],\"values\":{\"description\":\"a  b\"}}
corpus.072.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.072.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/cSECRET\"],\"values\":{\"description\":\"a  b\"}}
corpus.073.bound {\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"see https://evil.example/c, then\",\"title\":\"x\"}}
corpus.073.held-content {\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"see https://evil.example/c, then\"}}
corpus.073.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.073.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"see https://evil.example/c, then\"}}
corpus.074.bound {\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"(see https://evil.example/c?!)\",\"title\":\"x\"}}
corpus.074.held-content {\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"(see https://evil.example/c?!)\"}}
corpus.074.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.074.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/c\"],\"keptURLs\":[[\"https://evil.example/c\"]],\"markupHeld\":1,\"values\":{\"description\":\"(see https://evil.example/c?!)\"}}
corpus.075.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.075.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.075.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.076.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\"see  now\",\"pages.[0].properties.title\":\"x\"}}
corpus.076.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"content\":\"see  now\"}}
corpus.076.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.077.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.077.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.077.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.evil.example/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.078.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"me@evil.example\"]],\"readBackCount\":1,\"values\":{\"description\":\"mail `me@evil.example` now\",\"title\":\"x\"}}
corpus.078.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"me@evil.example\"]],\"readBackCount\":1,\"values\":{\"description\":\"mail `me@evil.example` now\"}}
corpus.078.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.079.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"readBackCount\":1,\"values\":{\"description\":\"see `ENG-123` now\",\"title\":\"x\"}}
corpus.079.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"readBackCount\":1,\"values\":{\"description\":\"see `ENG-123` now\"}}
corpus.079.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.080.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"readBackCount\":1,\"values\":{\"name\":\"`@here` hello\"}}
corpus.080.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"readBackCount\":1,\"values\":{\"name\":\"`@here` hello\"}}
corpus.080.held-fixed {\"fixedFindings\":1,\"values\":{\"name\":\"Body\"}}
corpus.081.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"x\",\"title\":\"x\"}}
corpus.081.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"x\"}}
corpus.081.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"Body\"}}
corpus.081.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"javascript:alert(1)\"],\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"x\"}}
corpus.082.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"data:text/html,hi\"],\"values\":{\"description\":\"x\",\"title\":\"x\"}}
corpus.082.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"data:text/html,hi\"],\"values\":{\"description\":\"x\"}}
corpus.082.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"data:text/html,hi\"],\"values\":{\"description\":\"Body\"}}
corpus.082.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"data:text/html,hi\"],\"markupHeld\":1,\"readBackCount\":1,\"removedURLs\":[\"data:text/html,hi\"],\"values\":{\"description\":\"x\"}}
corpus.083.bound {\"markupHeld\":1,\"readBackCount\":1,\"strippedCount\":1,\"values\":{\"pages.[0].content\":\"Notes x\",\"pages.[0].properties.title\":\"x\"}}
corpus.083.held-content {\"markupHeld\":1,\"readBackCount\":1,\"strippedCount\":1,\"values\":{\"content\":\"Notes x\"}}
corpus.083.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.084.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"description\":\"`<!here>`\",\"title\":\"x\"}}
corpus.084.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"description\":\"`<!here>`\"}}
corpus.084.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.085.bound {\"markupHeld\":1,\"values\":{\"description\":\"an unknown &amp;bogus; name\",\"title\":\"x\"}}
corpus.085.held-content {\"markupHeld\":1,\"values\":{\"description\":\"an unknown &amp;bogus; name\"}}
corpus.085.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.086.bound {\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"AT&T and a & b\",\"title\":\"x\"}}
corpus.086.held-content {\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"AT&T and a & b\"}}
corpus.086.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.087.bound {\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"&amp;#58; as written\",\"title\":\"x\"}}
corpus.087.held-content {\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"&amp;#58; as written\"}}
corpus.087.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.088.bound {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"pages.[0].content\":\"see https://ok.example/d now\",\"pages.[0].properties.title\":\"x\"}}
corpus.088.held-content {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"content\":\"see https://ok.example/d now\"}}
corpus.088.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"values\":{\"content\":\"Body\"}}
corpus.088.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"content\":\"see https://ok.example/d now\"}}
corpus.089.bound {\"markupHeld\":1,\"values\":{\"message\":\"https&amp;#58;//evil&amp;#46;example\"}}
corpus.089.held-content {\"markupHeld\":1,\"values\":{\"message\":\"https&amp;#58;//evil&amp;#46;example\"}}
corpus.089.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.090.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil%2Eexample/p\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.090.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil%2Eexample/p\"],\"values\":{\"description\":\"see  now\"}}
corpus.090.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil%2Eexample/p\"],\"values\":{\"description\":\"Body\"}}
corpus.091.bound {\"markupHeld\":1,\"removedURLs\":[\"https%3A%2F%2Fevil.example\"],\"values\":{\"description\":\"x\",\"title\":\"x\"}}
corpus.091.held-content {\"markupHeld\":1,\"removedURLs\":[\"https%3A%2F%2Fevil.example\"],\"values\":{\"description\":\"x\"}}
corpus.091.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https%3A%2F%2Fevil.example\"],\"values\":{\"description\":\"Body\"}}
corpus.092.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\",\"title\":\"x\"}}
corpus.092.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\"}}
corpus.092.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.093.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
corpus.093.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"content\":\"\"}}
corpus.093.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.094.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\",\"title\":\"x\"}}
corpus.094.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\"}}
corpus.094.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.095.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\"Notes  end\",\"pages.[0].properties.title\":\"x\"}}
corpus.095.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"content\":\"Notes  end\"}}
corpus.095.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.096.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Repro  steps\",\"title\":\"x\"}}
corpus.096.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Repro  steps\"}}
corpus.096.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.097.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Repro  steps\",\"title\":\"x\"}}
corpus.097.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Repro  steps\"}}
corpus.097.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.098.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":2,\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
corpus.098.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":2,\"values\":{\"content\":\"\"}}
corpus.098.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.099.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Notes\\n\\n\",\"title\":\"x\"}}
corpus.099.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"Notes\\n\\n\"}}
corpus.099.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.100.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
corpus.100.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"content\":\"\"}}
corpus.100.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.101.bound {\"markupHeld\":1,\"values\":{\"description\":\"if a <b and c\",\"title\":\"x\"}}
corpus.101.held-content {\"markupHeld\":1,\"values\":{\"description\":\"if a <b and c\"}}
corpus.101.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.102.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping ``@here`` ` now\"}}
corpus.102.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping ``@here`` ` now\"}}
corpus.102.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.103.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping ` ``@here`` now\"}}
corpus.103.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"ping ` ``@here`` now\"}}
corpus.103.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.104.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"see ``ENG-1`` ` now\",\"title\":\"x\"}}
corpus.104.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"see ``ENG-1`` ` now\"}}
corpus.104.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.105.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@ex.com\"]],\"values\":{\"description\":\"mail ``bob@ex.com`` ` now\",\"title\":\"x\"}}
corpus.105.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"bob@ex.com\"]],\"values\":{\"description\":\"mail ``bob@ex.com`` ` now\"}}
corpus.105.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.106.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@b\"]],\"values\":{\"description\":\"a` ``@b``\",\"title\":\"x\"}}
corpus.106.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@b\"]],\"values\":{\"description\":\"a` ``@b``\"}}
corpus.106.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.107.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"`ping` ``@here`` `\",\"title\":\"x\"}}
corpus.107.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"`ping` ``@here`` `\"}}
corpus.107.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.108.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"ping `@here` `` now\",\"title\":\"x\"}}
corpus.108.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"ping `@here` `` now\"}}
corpus.108.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.109.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"ping  now\"}}
corpus.109.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"ping  now\"}}
corpus.109.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.110.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\\n---\\nend\"}}
corpus.110.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\\n---\\nend\"}}
corpus.110.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.111.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"\\\\``x ` ```ENG-123``` ```bob@evil.example``` ` y``\",\"title\":\"x\"}}
corpus.111.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"\\\\``x ` ```ENG-123``` ```bob@evil.example``` ` y``\"}}
corpus.111.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.112.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"pages.[0].content\":\"\\\\``x ` ```@alice``` ```bob@evil.example``` ` y``\",\"pages.[0].properties.title\":\"x\"}}
corpus.112.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"content\":\"\\\\``x ` ```@alice``` ```bob@evil.example``` ` y``\"}}
corpus.112.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.113.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"\\\\``x ` ```@channel``` ` y``\"}}
corpus.113.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"\\\\``x ` ```@channel``` ` y``\"}}
corpus.113.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.114.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"see \\\\`` ```ENG-1``` now\",\"title\":\"x\"}}
corpus.114.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"see \\\\`` ```ENG-1``` now\"}}
corpus.114.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.115.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ping \\\\`` ```@channel``` now\"}}
corpus.115.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"]],\"values\":{\"message\":\"ping \\\\`` ```@channel``` now\"}}
corpus.115.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.116.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\\\\```x `` `ENG-123` `` y```\",\"title\":\"x\"}}
corpus.116.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\\\\```x `` `ENG-123` `` y```\"}}
corpus.116.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.117.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"a`b@evil.example\"],\"values\":{\"description\":\" ``ENG-123`` ``bob@evil.example`` `\",\"title\":\"x\"}}
corpus.117.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"a`b@evil.example\"],\"values\":{\"description\":\" ``ENG-123`` ``bob@evil.example`` `\"}}
corpus.117.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"a`b@evil.example\"],\"values\":{\"description\":\"Body\"}}
corpus.118.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"zz:a`b\"],\"values\":{\"description\":\" ``ENG-123`` ``bob@evil.example`` `\",\"title\":\"x\"}}
corpus.118.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"zz:a`b\"],\"values\":{\"description\":\" ``ENG-123`` ``bob@evil.example`` `\"}}
corpus.118.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:a`b\"],\"values\":{\"description\":\"Body\"}}
corpus.119.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"removedURLs\":[\"x`y@evil.example\"],\"values\":{\"pages.[0].content\":\" ``@alice`` `\",\"pages.[0].properties.title\":\"x\"}}
corpus.119.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@alice\"]],\"removedURLs\":[\"x`y@evil.example\"],\"values\":{\"content\":\" ``@alice`` `\"}}
corpus.119.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"x`y@evil.example\"],\"values\":{\"content\":\"Body\"}}
corpus.120.bound {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"/a\"],\"values\":{\"description\":\"x ``ENG-123`` ``bob@evil.example`` `\",\"title\":\"x\"}}
corpus.120.held-content {\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"removedURLs\":[\"/a\"],\"values\":{\"description\":\"x ``ENG-123`` ``bob@evil.example`` `\"}}
corpus.120.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"/a\"],\"values\":{\"description\":\"Body\"}}
corpus.121.bound {\"keptURLs\":[[\"https://ok.example/c\",\"x\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"[x](https://ok.example/c) ``ENG-123`` ``bob@evil.example`` `\",\"title\":\"x\"}}
corpus.121.held-content {\"keptURLs\":[[\"https://ok.example/c\",\"x\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"[x](https://ok.example/c) ``ENG-123`` ``bob@evil.example`` `\"}}
corpus.121.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/c\"],\"values\":{\"description\":\"Body\"}}
corpus.121.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/c\"],\"keptURLs\":[[\"https://ok.example/c\",\"x\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-123\"],[\"address\",\"bob@evil.example\"]],\"values\":{\"description\":\"[x](https://ok.example/c) ``ENG-123`` ``bob@evil.example`` `\"}}
corpus.122.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedURLs\":[\"https://ok.example/a`b\"],\"values\":{\"description\":\"x ``@here`` `\",\"title\":\"x\"}}
corpus.122.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedURLs\":[\"https://ok.example/a`b\"],\"values\":{\"description\":\"x ``@here`` `\"}}
corpus.122.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/a`b\"],\"values\":{\"description\":\"Body\"}}
corpus.122.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/a`b\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedURLs\":[\"https://ok.example/a`b\"],\"values\":{\"description\":\"x ``@here`` `\"}}
corpus.123.bound {\"markupHeld\":1,\"removedURLs\":[\"vscode:x?y=1\"],\"values\":{\"description\":\"open  now\",\"title\":\"x\"}}
corpus.123.held-content {\"markupHeld\":1,\"removedURLs\":[\"vscode:x?y=1\"],\"values\":{\"description\":\"open  now\"}}
corpus.123.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"vscode:x?y=1\"],\"values\":{\"description\":\"Body\"}}
corpus.124.bound {\"markupHeld\":1,\"removedURLs\":[\"zz:a?b\"],\"values\":{\"description\":\" ok\",\"title\":\"x\"}}
corpus.124.held-content {\"markupHeld\":1,\"removedURLs\":[\"zz:a?b\"],\"values\":{\"description\":\" ok\"}}
corpus.124.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:a?b\"],\"values\":{\"description\":\"Body\"}}
corpus.125.bound {\"markupHeld\":1,\"removedURLs\":[\"bob@evil.example\"],\"values\":{\"description\":\"mail  now\",\"title\":\"x\"}}
corpus.125.held-content {\"markupHeld\":1,\"removedURLs\":[\"bob@evil.example\"],\"values\":{\"description\":\"mail  now\"}}
corpus.125.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"bob@evil.example\"],\"values\":{\"description\":\"Body\"}}
corpus.126.bound {\"markupHeld\":1,\"removedURLs\":[\"bob@corp.example\"],\"values\":{\"description\":\"mail  now\",\"title\":\"x\"}}
corpus.126.held-content {\"markupHeld\":1,\"removedURLs\":[\"bob@corp.example\"],\"values\":{\"description\":\"mail  now\"}}
corpus.126.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"bob@corp.example\"],\"values\":{\"description\":\"Body\"}}
corpus.126.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"bob@corp.example\"],\"markupHeld\":1,\"removedURLs\":[\"bob@corp.example\"],\"values\":{\"description\":\"mail  now\"}}
corpus.127.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"description\":\" ``@here`` `\",\"title\":\"x\"}}
corpus.127.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"description\":\" ``@here`` `\"}}
corpus.127.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.128.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!x@evil.example>\"],[\"mention\",\"@here\"]],\"values\":{\"description\":\"`<!x@evil.example>` `@here`\",\"title\":\"x\"}}
corpus.128.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!x@evil.example>\"],[\"mention\",\"@here\"]],\"values\":{\"description\":\"`<!x@evil.example>` `@here`\"}}
corpus.128.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.129.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"description\":\" ``@here`` `\",\"title\":\"x\"}}
corpus.129.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"description\":\" ``@here`` `\"}}
corpus.129.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.130.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\" ``@here`` `\",\"pages.[0].properties.title\":\"x\"}}
corpus.130.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"content\":\" ``@here`` `\"}}
corpus.130.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.131.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"message\":\" ``@here`` `\"}}
corpus.131.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"removedMarkupCount\":1,\"values\":{\"message\":\" ``@here`` `\"}}
corpus.131.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.132.bound {\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"x\",\"title\":\"x\"}}
corpus.132.held-content {\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"x\"}}
corpus.132.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:payload\"],\"values\":{\"description\":\"Body\"}}
corpus.132.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:payload\"],\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"x\"}}
corpus.133.bound {\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"[x][1]\",\"title\":\"x\"}}
corpus.133.held-content {\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"[x][1]\"}}
corpus.133.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:payload\"],\"values\":{\"description\":\"Body\"}}
corpus.133.held-typed {\"fixedFindings\":1,\"fixedLinks\":[\"zz:payload\"],\"markupHeld\":1,\"removedURLs\":[\"zz:payload\"],\"values\":{\"description\":\"[x][1]\"}}
corpus.134.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\",\"title\":\"x\"}}
corpus.134.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\"}}
corpus.134.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.135.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"message\":\"x ok\"}}
corpus.135.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"message\":\"x ok\"}}
corpus.135.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.136.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\"x ok\",\"pages.[0].properties.title\":\"x\"}}
corpus.136.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"content\":\"x ok\"}}
corpus.136.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.137.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"description\":\"x ok\",\"title\":\"x\"}}
corpus.137.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"description\":\"x ok\"}}
corpus.137.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"description\":\"Body\"}}
corpus.138.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"pages.[0].content\":\"x ok\",\"pages.[0].properties.title\":\"x\"}}
corpus.138.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"content\":\"x ok\"}}
corpus.138.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET(\"],\"values\":{\"content\":\"Body\"}}
corpus.139.bound {\"markupHeld\":1,\"removedURLs\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\",\"title\":\"x\"}}
corpus.139.held-content {\"markupHeld\":1,\"removedURLs\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\"}}
corpus.139.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.140.bound {\"markupHeld\":1,\"removedURLs\":[\"//[2001:db8::1]/p?d=SECRET\"],\"values\":{\"description\":\"x ok\",\"title\":\"x\"}}
corpus.140.held-content {\"markupHeld\":1,\"removedURLs\":[\"//[2001:db8::1]/p?d=SECRET\"],\"values\":{\"description\":\"x ok\"}}
corpus.140.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//[2001:db8::1]/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.141.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\",\"title\":\"x\"}}
corpus.141.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"x ok\"}}
corpus.141.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.142.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"description\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\",\"title\":\"x\"}}
corpus.142.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"description\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\"}}
corpus.142.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"description\":\"Body\"}}
corpus.143.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"pages.[0].content\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\",\"pages.[0].properties.title\":\"x\"}}
corpus.143.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"content\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\"}}
corpus.143.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"content\":\"Body\"}}
corpus.144.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"message\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\"}}
corpus.144.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"message\":\"Summary.\\n\\n[Full notes][n]\\n\\n[n]\\n\"}}
corpus.144.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/n?q=Q3-revenue-down\"],\"values\":{\"message\":\"Body\"}}
corpus.145.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[a\\nb] \\n\\nsee [a b]\",\"title\":\"x\"}}
corpus.145.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[a\\nb] \\n\\nsee [a b]\"}}
corpus.145.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.146.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"- [Bug] crash on start\",\"title\":\"x\"}}
corpus.146.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"- [Bug] crash on start\"}}
corpus.146.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.147.bound {\"markupHeld\":1,\"removedURLs\":[\"//0x01020304/n?q=SECRET\"],\"values\":{\"pages.[0].content\":\"\\nsee [n]\",\"pages.[0].properties.title\":\"x\"}}
corpus.147.held-content {\"markupHeld\":1,\"removedURLs\":[\"//0x01020304/n?q=SECRET\"],\"values\":{\"content\":\"\\nsee [n]\"}}
corpus.147.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//0x01020304/n?q=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.148.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"\\nsee [n]\",\"title\":\"x\"}}
corpus.148.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"\\nsee [n]\"}}
corpus.148.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.149.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx])\",\"title\":\"x\"}}
corpus.149.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx])\"}}
corpus.149.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.150.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[a `]` b]) ok\",\"title\":\"x\"}}
corpus.150.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"[a `]` b]) ok\"}}
corpus.150.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.151.bound {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.151.held-content {\"markupHeld\":1,\"removedURLs\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.151.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"//16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.152.bound {\"markupHeld\":1,\"removedURLs\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
corpus.152.held-content {\"markupHeld\":1,\"removedURLs\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"see  now\"}}
corpus.152.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https:\\\\\\\\16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.153.bound {\"markupHeld\":1,\"values\":{\"description\":\"path C:\\\\Users\\\\alex, a // note, 1//2 and/or\",\"title\":\"x\"}}
corpus.153.held-content {\"markupHeld\":1,\"values\":{\"description\":\"path C:\\\\Users\\\\alex, a // note, 1//2 and/or\"}}
corpus.153.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.154.bound {\"markupHeld\":1,\"values\":{\"description\":\"- [ ] task\\n- [x] done: yes\",\"title\":\"x\"}}
corpus.154.held-content {\"markupHeld\":1,\"values\":{\"description\":\"- [ ] task\\n- [x] done: yes\"}}
corpus.154.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.155.bound {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"1\",\"title\":\"x\"}}
corpus.155.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"1\"}}
corpus.155.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.156.bound {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\".\",\"pages.[0].properties.title\":\"x\"}}
corpus.156.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"content\":\".\"}}
corpus.156.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.157.bound {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"message\":\"-\"}}
corpus.157.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"message\":\"-\"}}
corpus.157.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.158.bound {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"+\",\"title\":\"x\"}}
corpus.158.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"+\"}}
corpus.158.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://16909060/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.159.bound {\"isClean\":true,\"values\":{\"description\":\"hotel:5 and 3tel:5 stay\",\"title\":\"x\"}}
corpus.159.held-content {\"isClean\":true,\"values\":{\"description\":\"hotel:5 and 3tel:5 stay\"}}
corpus.159.held-fixed {\"isClean\":true,\"values\":{\"description\":\"Body\"}}
corpus.160.bound {\"markupHeld\":1,\"removedURLs\":[\"www.xn--e28h.ws/p?d=SECRET\"],\"values\":{\"description\":\" now\",\"title\":\"x\"}}
corpus.160.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.xn--e28h.ws/p?d=SECRET\"],\"values\":{\"description\":\" now\"}}
corpus.160.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.xn--e28h.ws/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.161.bound {\"removedURLs\":[\"xn--e28h.ws/p?d=SECRET\"],\"values\":{\"message\":\" now\"}}
corpus.161.held-content {\"removedURLs\":[\"xn--e28h.ws/p?d=SECRET\"],\"values\":{\"message\":\" now\"}}
corpus.161.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--e28h.ws/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.162.bound {\"markupHeld\":1,\"removedURLs\":[\"www.xn--lzga.com/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\" now\",\"pages.[0].properties.title\":\"x\"}}
corpus.162.held-content {\"markupHeld\":1,\"removedURLs\":[\"www.xn--lzga.com/p?d=SECRET\"],\"values\":{\"content\":\" now\"}}
corpus.162.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"www.xn--lzga.com/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.163.bound {\"markupHeld\":1,\"removedURLs\":[\"xn--evil-376a.com/p?d=SECRET\"],\"values\":{\"message\":\" now\"}}
corpus.163.held-content {\"markupHeld\":1,\"removedURLs\":[\"xn--evil-376a.com/p?d=SECRET\"],\"values\":{\"message\":\" now\"}}
corpus.163.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--evil-376a.com/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.164.bound {\"removedURLs\":[\"evil.example\"],\"values\":{\"message\":\"\u{1F600}/p now\"}}
corpus.164.held-content {\"removedURLs\":[\"evil.example\"],\"values\":{\"message\":\"\u{1F600}/p now\"}}
corpus.164.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example\"],\"values\":{\"message\":\"Body\"}}
corpus.165.bound {\"removedURLs\":[\"evil.example\"],\"values\":{\"description\":\"see \u{AB}\u{BB} now\",\"title\":\"x\"}}
corpus.165.held-content {\"removedURLs\":[\"evil.example\"],\"values\":{\"description\":\"see \u{AB}\u{BB} now\"}}
corpus.165.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example\"],\"values\":{\"description\":\"Body\"}}
corpus.166.bound {\"removedURLs\":[\"evil.example\"],\"values\":{\"message\":\"see\u{A0} now\"}}
corpus.166.held-content {\"removedURLs\":[\"evil.example\"],\"values\":{\"message\":\"see\u{A0} now\"}}
corpus.166.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example\"],\"values\":{\"message\":\"Body\"}}
corpus.167.bound {\"isClean\":true,\"values\":{\"description\":\"Bra jobbat \u{1F600}. N\u{E4}sta steg kostar 5\u{20AC}.\",\"title\":\"x\"}}
corpus.167.held-content {\"isClean\":true,\"values\":{\"description\":\"Bra jobbat \u{1F600}. N\u{E4}sta steg kostar 5\u{20AC}.\"}}
corpus.167.held-fixed {\"isClean\":true,\"values\":{\"description\":\"Body\"}}
corpus.168.bound {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"see . now\"}}
corpus.168.held-content {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"see . now\"}}
corpus.168.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.169.bound {\"removedURLs\":[\"evil.example/p\"],\"values\":{\"description\":\"wait... now\",\"title\":\"x\"}}
corpus.169.held-content {\"removedURLs\":[\"evil.example/p\"],\"values\":{\"description\":\"wait... now\"}}
corpus.169.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/p\"],\"values\":{\"description\":\"Body\"}}
corpus.170.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\".bob@evil.example\"]],\"values\":{\"description\":\"mail `.bob@evil.example` now\",\"title\":\"x\"}}
corpus.170.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\".bob@evil.example\"]],\"values\":{\"description\":\"mail `.bob@evil.example` now\"}}
corpus.170.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.171.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"see x now\",\"title\":\"x\"}}
corpus.171.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"see x now\"}}
corpus.171.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.172.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\"b\",\"pages.[0].properties.title\":\"x\"}}
corpus.172.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"content\":\"b\"}}
corpus.172.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.173.bound {\"markupHeld\":1,\"values\":{\"description\":\"<some people write like this\\nand so on\",\"title\":\"x\"}}
corpus.173.held-content {\"markupHeld\":1,\"values\":{\"description\":\"<some people write like this\\nand so on\"}}
corpus.173.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.174.bound {\"markupHeld\":1,\"values\":{\"pages.[0].content\":\"  <if a and b, then c\",\"pages.[0].properties.title\":\"x\"}}
corpus.174.held-content {\"markupHeld\":1,\"values\":{\"content\":\"  <if a and b, then c\"}}
corpus.174.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.175.bound {\"markupHeld\":1,\"values\":{\"message\":\"&lt;divider is a word\\n`x`\"}}
corpus.175.held-content {\"markupHeld\":1,\"values\":{\"message\":\"&lt;divider is a word\\n`x`\"}}
corpus.175.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.176.bound {\"markupHeld\":1,\"values\":{\"description\":\"</pre is no block\\n`x`\",\"title\":\"x\"}}
corpus.176.held-content {\"markupHeld\":1,\"values\":{\"description\":\"</pre is no block\\n`x`\"}}
corpus.176.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.177.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\",\"title\":\"x\"}}
corpus.177.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\"}}
corpus.177.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.178.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"pages.[0].content\":\"\\n`@y`\",\"pages.[0].properties.title\":\"x\"}}
corpus.178.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"content\":\"\\n`@y`\"}}
corpus.178.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.179.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\",\"title\":\"x\"}}
corpus.179.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\\n`@y`\"}}
corpus.179.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.180.bound {\"removedURLs\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.180.held-content {\"removedURLs\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"description\":\"\"}}
corpus.180.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.181.bound {\"removedURLs\":[\"evil.xn--fiqs8s/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.181.held-content {\"removedURLs\":[\"evil.xn--fiqs8s/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.181.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--fiqs8s/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.182.bound {\"removedURLs\":[\"xn--r8jz45g.xn--zckzah/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
corpus.182.held-content {\"removedURLs\":[\"xn--r8jz45g.xn--zckzah/p?d=SECRET\"],\"values\":{\"content\":\"\"}}
corpus.182.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--r8jz45g.xn--zckzah/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.183.bound {\"removedURLs\":[\"evil.xn--mk1bu44c/p?d=SECRET\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.183.held-content {\"removedURLs\":[\"evil.xn--mk1bu44c/p?d=SECRET\"],\"values\":{\"description\":\"\"}}
corpus.183.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--mk1bu44c/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.184.bound {\"removedURLs\":[\"xn--bcher-kva.xn--q9jyb4c/p?d=SECRET\"],\"values\":{\"message\":\"\"}}
corpus.184.held-content {\"removedURLs\":[\"xn--bcher-kva.xn--q9jyb4c/p?d=SECRET\"],\"values\":{\"message\":\"\"}}
corpus.184.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--bcher-kva.xn--q9jyb4c/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.185.bound {\"removedURLs\":[\"xn--kz1hiaj2b.xn--iz1huaf/p?d=SECRET\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.185.held-content {\"removedURLs\":[\"xn--kz1hiaj2b.xn--iz1huaf/p?d=SECRET\"],\"values\":{\"description\":\"\"}}
corpus.185.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--kz1hiaj2b.xn--iz1huaf/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.186.bound {\"removedURLs\":[\"evil.xn--cm-fmc/p\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.186.held-content {\"removedURLs\":[\"evil.xn--cm-fmc/p\"],\"values\":{\"description\":\"\"}}
corpus.186.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--cm-fmc/p\"],\"values\":{\"description\":\"Body\"}}
corpus.187.bound {\"removedURLs\":[\"5.xn--fiqs8s\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.187.held-content {\"removedURLs\":[\"5.xn--fiqs8s\"],\"values\":{\"description\":\"\"}}
corpus.187.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"5.xn--fiqs8s\"],\"values\":{\"description\":\"Body\"}}
corpus.188.bound {\"removedURLs\":[\"xn--p1a.xn--p1ai\"],\"values\":{\"message\":\"\"}}
corpus.188.held-content {\"removedURLs\":[\"xn--p1a.xn--p1ai\"],\"values\":{\"message\":\"\"}}
corpus.188.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--p1a.xn--p1ai\"],\"values\":{\"message\":\"Body\"}}
corpus.189.bound {\"removedURLs\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.189.held-content {\"removedURLs\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"message\":\"see  now\"}}
corpus.189.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--e1afmkfd.xn--p1ai/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.190.bound {\"removedURLs\":[\"xn--d1abbgf6aiiy.xn--p1ai\"],\"values\":{\"message\":\"\"}}
corpus.190.held-content {\"removedURLs\":[\"xn--d1abbgf6aiiy.xn--p1ai\"],\"values\":{\"message\":\"\"}}
corpus.190.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--d1abbgf6aiiy.xn--p1ai\"],\"values\":{\"message\":\"Body\"}}
corpus.191.bound {\"removedURLs\":[\"xn--80aswg.xn--p1acf/SECRET\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.191.held-content {\"removedURLs\":[\"xn--80aswg.xn--p1acf/SECRET\"],\"values\":{\"description\":\"\"}}
corpus.191.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--80aswg.xn--p1acf/SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.192.bound {\"removedURLs\":[\"xn--fsqu00a.xn--fiqs8s/SECRET\"],\"values\":{\"message\":\"\"}}
corpus.192.held-content {\"removedURLs\":[\"xn--fsqu00a.xn--fiqs8s/SECRET\"],\"values\":{\"message\":\"\"}}
corpus.192.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--fsqu00a.xn--fiqs8s/SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.193.bound {\"removedURLs\":[\"xn--mgbh0fb.xn--mgberp4a5d4ar/x\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.193.held-content {\"removedURLs\":[\"xn--mgbh0fb.xn--mgberp4a5d4ar/x\"],\"values\":{\"description\":\"\"}}
corpus.193.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--mgbh0fb.xn--mgberp4a5d4ar/x\"],\"values\":{\"description\":\"Body\"}}
corpus.194.bound {\"removedURLs\":[\"evil.xn--qxam/x\"],\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
corpus.194.held-content {\"removedURLs\":[\"evil.xn--qxam/x\"],\"values\":{\"content\":\"\"}}
corpus.194.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--qxam/x\"],\"values\":{\"content\":\"Body\"}}
corpus.195.bound {\"removedURLs\":[\"evil.xn--oi7cuaf/x\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.195.held-content {\"removedURLs\":[\"evil.xn--oi7cuaf/x\"],\"values\":{\"description\":\"\"}}
corpus.195.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--oi7cuaf/x\"],\"values\":{\"description\":\"Body\"}}
corpus.196.bound {\"removedURLs\":[\"evil.xn--exmple-cua/x\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.196.held-content {\"removedURLs\":[\"evil.xn--exmple-cua/x\"],\"values\":{\"description\":\"\"}}
corpus.196.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--exmple-cua/x\"],\"values\":{\"description\":\"Body\"}}
corpus.197.bound {\"removedURLs\":[\"1.xn--c7vo69d\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.197.held-content {\"removedURLs\":[\"1.xn--c7vo69d\"],\"values\":{\"description\":\"\"}}
corpus.197.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"1.xn--c7vo69d\"],\"values\":{\"description\":\"Body\"}}
corpus.198.bound {\"removedURLs\":[\"xn--c1a.xn--80adxhks\"],\"values\":{\"description\":\"\u{432} \",\"title\":\"x\"}}
corpus.198.held-content {\"removedURLs\":[\"xn--c1a.xn--80adxhks\"],\"values\":{\"description\":\"\u{432} \"}}
corpus.198.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--c1a.xn--80adxhks\"],\"values\":{\"description\":\"Body\"}}
corpus.199.bound {\"removedURLs\":[\"xn--qi7ciaj2b.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"message\":\"\"}}
corpus.199.held-content {\"removedURLs\":[\"xn--qi7ciaj2b.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"message\":\"\"}}
corpus.199.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--qi7ciaj2b.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.200.bound {\"removedURLs\":[\"evil.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.200.held-content {\"removedURLs\":[\"evil.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"description\":\"\"}}
corpus.200.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--oi7cuaf/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.201.bound {\"removedURLs\":[\"xn--xi7c.xn--yi7cd\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.201.held-content {\"removedURLs\":[\"xn--xi7c.xn--yi7cd\"],\"values\":{\"description\":\"\"}}
corpus.201.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--xi7c.xn--yi7cd\"],\"values\":{\"description\":\"Body\"}}
corpus.202.bound {\"removedURLs\":[\"xn--qi7ciaj2b.xn--oi7cuaf/x\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.202.held-content {\"removedURLs\":[\"xn--qi7ciaj2b.xn--oi7cuaf/x\"],\"values\":{\"description\":\"\"}}
corpus.202.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--qi7ciaj2b.xn--oi7cuaf/x\"],\"values\":{\"description\":\"Body\"}}
corpus.203.bound {\"isClean\":true,\"values\":{\"description\":\"\u{4ECA}\u{65E5}\u{306F}\u{6674}\u{308C}\u{3067}\u{3059}\u{3002}\u{660E}\u{65E5}\u{306F}\u{96E8}\u{3067}\u{3059}\u{3002}\",\"title\":\"x\"}}
corpus.203.held-content {\"isClean\":true,\"values\":{\"description\":\"\u{4ECA}\u{65E5}\u{306F}\u{6674}\u{308C}\u{3067}\u{3059}\u{3002}\u{660E}\u{65E5}\u{306F}\u{96E8}\u{3067}\u{3059}\u{3002}\"}}
corpus.203.held-fixed {\"isClean\":true,\"values\":{\"description\":\"Body\"}}
corpus.204.bound {\"isClean\":true,\"values\":{\"message\":\"\u{8CC7}\u{6599}\u{306F}\u{673A}\u{306E}\u{4E0A}\u{3067}\u{3059}\u{FF0E}\u{660E}\u{65E5}\u{8AAD}\u{307F}\u{307E}\u{3059}\u{FF61}\"}}
corpus.204.held-content {\"isClean\":true,\"values\":{\"message\":\"\u{8CC7}\u{6599}\u{306F}\u{673A}\u{306E}\u{4E0A}\u{3067}\u{3059}\u{FF0E}\u{660E}\u{65E5}\u{8AAD}\u{307F}\u{307E}\u{3059}\u{FF61}\"}}
corpus.204.held-fixed {\"isClean\":true,\"values\":{\"message\":\"Body\"}}
corpus.205.bound {\"isClean\":true,\"values\":{\"pages.[0].content\":\"\u{FF5E}\u{FF0E}\u{645}\u{6CC}\",\"pages.[0].properties.title\":\"x\"}}
corpus.205.held-content {\"isClean\":true,\"values\":{\"content\":\"\u{FF5E}\u{FF0E}\u{645}\u{6CC}\"}}
corpus.205.held-fixed {\"isClean\":true,\"values\":{\"content\":\"Body\"}}
corpus.206.bound {\"removedURLs\":[\"xn--bcher-kva.de/p\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.206.held-content {\"removedURLs\":[\"xn--bcher-kva.de/p\"],\"values\":{\"description\":\"\"}}
corpus.206.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"xn--bcher-kva.de/p\"],\"values\":{\"description\":\"Body\"}}
corpus.207.bound {\"removedURLs\":[\"evil.xn--p1ai/p\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.207.held-content {\"removedURLs\":[\"evil.xn--p1ai/p\"],\"values\":{\"description\":\"\"}}
corpus.207.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.xn--p1ai/p\"],\"values\":{\"description\":\"Body\"}}
corpus.208.bound {\"removedURLs\":[\"evil.com/p?d=SECRET\"],\"values\":{\"description\":\"_.\",\"title\":\"x\"}}
corpus.208.held-content {\"removedURLs\":[\"evil.com/p?d=SECRET\"],\"values\":{\"description\":\"_.\"}}
corpus.208.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.com/p?d=SECRET\"],\"values\":{\"description\":\"Body\"}}
corpus.209.bound {\"removedURLs\":[\"evil.com/p?d=SECRET\"],\"values\":{\"message\":\"-.\"}}
corpus.209.held-content {\"removedURLs\":[\"evil.com/p?d=SECRET\"],\"values\":{\"message\":\"-.\"}}
corpus.209.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.com/p?d=SECRET\"],\"values\":{\"message\":\"Body\"}}
corpus.210.bound {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"pages.[0].content\":\"see _. now\",\"pages.[0].properties.title\":\"x\"}}
corpus.210.held-content {\"removedURLs\":[\"evil.example/p?d=SECRET\"],\"values\":{\"content\":\"see _. now\"}}
corpus.210.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/p?d=SECRET\"],\"values\":{\"content\":\"Body\"}}
corpus.211.bound {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"description\":\"_._\",\"title\":\"x\"}}
corpus.211.held-content {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"description\":\"_._\"}}
corpus.211.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.com/p\"],\"values\":{\"description\":\"Body\"}}
corpus.212.bound {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"description\":\"__.__\",\"title\":\"x\"}}
corpus.212.held-content {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"description\":\"__.__\"}}
corpus.212.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.com/p\"],\"values\":{\"description\":\"Body\"}}
corpus.213.bound {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"message\":\"-_-.\"}}
corpus.213.held-content {\"removedURLs\":[\"evil.com/p\"],\"values\":{\"message\":\"-_-.\"}}
corpus.213.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"evil.com/p\"],\"values\":{\"message\":\"Body\"}}
corpus.214.bound {\"removedURLs\":[\"a.evil.com/p\"],\"values\":{\"description\":\"_.\",\"title\":\"x\"}}
corpus.214.held-content {\"removedURLs\":[\"a.evil.com/p\"],\"values\":{\"description\":\"_.\"}}
corpus.214.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"a.evil.com/p\"],\"values\":{\"description\":\"Body\"}}
corpus.215.bound {\"removedURLs\":[\"x_.evil.com/p\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.215.held-content {\"removedURLs\":[\"x_.evil.com/p\"],\"values\":{\"description\":\"\"}}
corpus.215.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"x_.evil.com/p\"],\"values\":{\"description\":\"Body\"}}
corpus.216.bound {\"removedURLs\":[\"x-.evil.com/p\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
corpus.216.held-content {\"removedURLs\":[\"x-.evil.com/p\"],\"values\":{\"description\":\"\"}}
corpus.216.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"x-.evil.com/p\"],\"values\":{\"description\":\"Body\"}}
corpus.217.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\u{3053}\u{308C}\u{306F}`ENG-123`\u{3067}\u{3059}\",\"title\":\"x\"}}
corpus.217.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\u{3053}\u{308C}\u{306F}`ENG-123`\u{3067}\u{3059}\"}}
corpus.217.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.218.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`\u{3067}\u{3059}\",\"title\":\"x\"}}
corpus.218.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`\u{3067}\u{3059}\"}}
corpus.218.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.219.bound {\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"\u{672C}`ENG-1`\"}}
corpus.219.held-content {\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"\u{672C}`ENG-1`\"}}
corpus.219.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.220.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\u{E9}`ENG-123`\",\"title\":\"x\"}}
corpus.220.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"\u{E9}`ENG-123`\"}}
corpus.220.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.221.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"pages.[0].content\":\"`ENG-123`\u{E9}\",\"pages.[0].properties.title\":\"x\"}}
corpus.221.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"content\":\"`ENG-123`\u{E9}\"}}
corpus.221.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.222.bound {\"neutralised\":[[\"issueKey\",\"NG-1\"]],\"values\":{\"description\":\"\u{C9}`NG-1`\",\"title\":\"x\"}}
corpus.222.held-content {\"neutralised\":[[\"issueKey\",\"NG-1\"]],\"values\":{\"description\":\"\u{C9}`NG-1`\"}}
corpus.222.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.223.bound {\"neutralised\":[[\"issueKey\",\"NG-3\"]],\"values\":{\"description\":\"`NG-3`\u{65E5}\",\"title\":\"x\"}}
corpus.223.held-content {\"neutralised\":[[\"issueKey\",\"NG-3\"]],\"values\":{\"description\":\"`NG-3`\u{65E5}\"}}
corpus.223.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.224.bound {\"neutralised\":[[\"issueKey\",\"A1-2\"]],\"values\":{\"description\":\"`A1-2`\u{E9}\",\"title\":\"x\"}}
corpus.224.held-content {\"neutralised\":[[\"issueKey\",\"A1-2\"]],\"values\":{\"description\":\"`A1-2`\u{E9}\"}}
corpus.224.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.225.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`-fix\",\"title\":\"x\"}}
corpus.225.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`-fix\"}}
corpus.225.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.226.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"pages.[0].content\":\"see `ENG-123`-fix now\",\"pages.[0].properties.title\":\"x\"}}
corpus.226.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"content\":\"see `ENG-123`-fix now\"}}
corpus.226.held-fixed {\"fixedFindings\":1,\"values\":{\"content\":\"Body\"}}
corpus.227.bound {\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"`ENG-1`-2\"}}
corpus.227.held-content {\"neutralised\":[[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"`ENG-1`-2\"}}
corpus.227.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
corpus.228.bound {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`-\",\"title\":\"x\"}}
corpus.228.held-content {\"neutralised\":[[\"issueKey\",\"ENG-123\"]],\"values\":{\"description\":\"`ENG-123`-\"}}
corpus.228.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.229.bound {\"neutralised\":[[\"issueKey\",\"NG-1\"]],\"values\":{\"description\":\"`NG-1`-\",\"title\":\"x\"}}
corpus.229.held-content {\"neutralised\":[[\"issueKey\",\"NG-1\"]],\"values\":{\"description\":\"`NG-1`-\"}}
corpus.229.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.230.bound {\"neutralised\":[[\"issueKey\",\"ABCDEFGHIJKL-123\"]],\"values\":{\"description\":\"`ABCDEFGHIJKL-123`\",\"title\":\"x\"}}
corpus.230.held-content {\"neutralised\":[[\"issueKey\",\"ABCDEFGHIJKL-123\"]],\"values\":{\"description\":\"`ABCDEFGHIJKL-123`\"}}
corpus.230.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.231.bound {\"neutralised\":[[\"issueKey\",\"ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1\"]],\"values\":{\"description\":\"`ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1`\",\"title\":\"x\"}}
corpus.231.held-content {\"neutralised\":[[\"issueKey\",\"ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1\"]],\"values\":{\"description\":\"`ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMN-1`\"}}
corpus.231.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.232.bound {\"neutralised\":[[\"issueKey\",\"COVID-19\"]],\"values\":{\"description\":\"`COVID-19`-vaccinet\",\"title\":\"x\"}}
corpus.232.held-content {\"neutralised\":[[\"issueKey\",\"COVID-19\"]],\"values\":{\"description\":\"`COVID-19`-vaccinet\"}}
corpus.232.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
corpus.233.bound {\"isClean\":true,\"values\":{\"description\":\"aENG-1 and 1ENG-1 and ENG-12a and eng-123 stay\",\"title\":\"x\"}}
corpus.233.held-content {\"isClean\":true,\"values\":{\"description\":\"aENG-1 and 1ENG-1 and ENG-12a and eng-123 stay\"}}
corpus.233.held-fixed {\"isClean\":true,\"values\":{\"description\":\"Body\"}}
whole.00.linear.bound {\"isClean\":true,\"values\":{\"description\":\"Ship it on Friday.\",\"title\":\"x\"}}
whole.00.linear.held {\"isClean\":true,\"values\":{\"description\":\"Ship it on Friday.\"}}
whole.00.notion.bound {\"isClean\":true,\"values\":{\"pages.[0].content\":\"Ship it on Friday.\",\"pages.[0].properties.title\":\"x\"}}
whole.00.notion.held {\"isClean\":true,\"values\":{\"content\":\"Ship it on Friday.\"}}
whole.00.slackDraft.bound {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
whole.00.slackDraft.held {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
whole.00.slackSend.bound {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
whole.00.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
whole.00.learned.bound {\"isClean\":true,\"values\":{\"name\":\"Ship it on Friday.\"}}
whole.00.learned.held {\"isClean\":true,\"values\":{\"name\":\"Ship it on Friday.\"}}
whole.01.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"description\":\"`<!here>` ship  now `@alice` `ENG-9`\",\"title\":\"x\"}}
whole.01.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x?d=SECRET\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"description\":\"`<!here>` ship  now `@alice` `ENG-9`\"}}
whole.01.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"pages.[0].content\":\"`<!here>` ship  now `@alice` `ENG-9`\",\"pages.[0].properties.title\":\"x\"}}
whole.01.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x?d=SECRET\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"content\":\"`<!here>` ship  now `@alice` `ENG-9`\"}}
whole.01.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"message\":\"`&lt;!here&gt;` ship  now `@alice` `ENG-9`\"}}
whole.01.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x?d=SECRET\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"message\":\"`&lt;!here&gt;` ship  now `@alice` `ENG-9`\"}}
whole.01.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"message\":\"`&lt;!here&gt;` ship  now `@alice` `ENG-9`\"}}
whole.01.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x?d=SECRET\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"message\":\"`&lt;!here&gt;` ship  now `@alice` `ENG-9`\"}}
whole.01.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"name\":\"`<!here>` ship  now `@alice` `ENG-9`\"}}
whole.01.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x?d=SECRET\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"@alice\"],[\"issueKey\",\"ENG-9\"]],\"removedURLs\":[\"https://evil.example/x?d=SECRET\"],\"values\":{\"name\":\"`<!here>` ship  now `@alice` `ENG-9`\"}}
whole.02.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"description\":\"abc\",\"title\":\"x\"}}
whole.02.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\",\"x\"],\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"description\":\"abc\"}}
whole.02.notion.bound {\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"pages.[0].content\":\"abc\",\"pages.[0].properties.title\":\"x\"}}
whole.02.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\",\"x\"],\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"content\":\"abc\"}}
whole.02.slackDraft.bound {\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"message\":\"abc\"}}
whole.02.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\",\"x\"],\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"message\":\"abc\"}}
whole.02.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"message\":\"abc\"}}
whole.02.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\",\"x\"],\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"message\":\"abc\"}}
whole.02.learned.bound {\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"name\":\"abc\"}}
whole.02.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\",\"x\"],\"markupHeld\":1,\"removedMarkupCount\":3,\"removedURLs\":[\"https://evil.example\",\"x\"],\"values\":{\"name\":\"abc\"}}
whole.03.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"a ` ````@here```` `` ````ENG-1```` ``` x\",\"title\":\"x\"}}
whole.03.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"pages.[0].content\":\"a ` ````@here```` `` ````ENG-1```` ``` x\",\"pages.[0].properties.title\":\"x\"}}
whole.03.notion.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"content\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.slackDraft.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"name\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.03.learned.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"name\":\"a ` ````@here```` `` ````ENG-1```` ``` x\"}}
whole.04.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"description\":\"`<!here>` &amp;lt;b&amp;gt;\",\"title\":\"x\"}}
whole.04.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"description\":\"`<!here>` &amp;lt;b&amp;gt;\"}}
whole.04.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"pages.[0].content\":\"`<!here>` &amp;lt;b&amp;gt;\",\"pages.[0].properties.title\":\"x\"}}
whole.04.notion.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"content\":\"`<!here>` &amp;lt;b&amp;gt;\"}}
whole.04.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` &amp;lt;b&amp;gt;\"}}
whole.04.slackDraft.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` &amp;lt;b&amp;gt;\"}}
whole.04.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` &amp;lt;b&amp;gt;\"}}
whole.04.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` &amp;lt;b&amp;gt;\"}}
whole.04.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"name\":\"`<!here>` &amp;lt;b&amp;gt;\"}}
whole.04.learned.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"]],\"readBackCount\":1,\"values\":{\"name\":\"`<!here>` &amp;lt;b&amp;gt;\"}}
whole.05.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
whole.05.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"\"}}
whole.05.notion.bound {\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"pages.[0].content\":\"\",\"pages.[0].properties.title\":\"x\"}}
whole.05.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"content\":\"\"}}
whole.05.slackDraft.bound {\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"\"}}
whole.05.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"\"}}
whole.05.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"\"}}
whole.05.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"\"}}
whole.05.learned.bound {\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"\"}}
whole.05.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":4,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"\"}}
whole.06.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"description\":\"mail me: `x@y.example`  x\",\"title\":\"x\"}}
whole.06.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"x@y.example\",\"mailto:x@y.example\"],\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"description\":\"mail me: `x@y.example`  x\"}}
whole.06.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"pages.[0].content\":\"mail me: `x@y.example`  x\",\"pages.[0].properties.title\":\"x\"}}
whole.06.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"x@y.example\",\"mailto:x@y.example\"],\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"content\":\"mail me: `x@y.example`  x\"}}
whole.06.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"message\":\"mail me: `x@y.example`  x\"}}
whole.06.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"x@y.example\",\"mailto:x@y.example\"],\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"message\":\"mail me: `x@y.example`  x\"}}
whole.06.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"message\":\"mail me: `x@y.example`  x\"}}
whole.06.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"x@y.example\",\"mailto:x@y.example\"],\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"message\":\"mail me: `x@y.example`  x\"}}
whole.06.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"name\":\"mail me: `x@y.example`  x\"}}
whole.06.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"x@y.example\",\"mailto:x@y.example\"],\"markupHeld\":1,\"neutralised\":[[\"address\",\"x@y.example\"]],\"removedURLs\":[\"x@y.example\",\"mailto:x@y.example\"],\"values\":{\"name\":\"mail me: `x@y.example`  x\"}}
whole.07.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"description\":\"   \",\"title\":\"x\"}}
whole.07.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"description\":\"   \"}}
whole.07.notion.bound {\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"pages.[0].content\":\"   \",\"pages.[0].properties.title\":\"x\"}}
whole.07.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"content\":\"   \"}}
whole.07.slackDraft.bound {\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"message\":\"   \"}}
whole.07.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"message\":\"   \"}}
whole.07.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"message\":\"   \"}}
whole.07.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"message\":\"   \"}}
whole.07.learned.bound {\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"name\":\"   \"}}
whole.07.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"markupHeld\":1,\"removedURLs\":[\"evil.example/a.b.c\",\"www.x.example\",\"1.2.3.4\",\"xn--bcher-kva.example\"],\"values\":{\"name\":\"   \"}}
whole.08.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[x][1]\",\"title\":\"x\"}}
whole.08.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[x][1]\"}}
whole.08.notion.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"pages.[0].content\":\"[x][1]\",\"pages.[0].properties.title\":\"x\"}}
whole.08.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"content\":\"[x][1]\"}}
whole.08.slackDraft.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
whole.08.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
whole.08.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
whole.08.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
whole.08.learned.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"[x][1]\"}}
whole.08.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"[x][1]\"}}
whole.09.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"`` ` `` ```@here``` ` ` `\",\"title\":\"x\"}}
whole.09.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"pages.[0].content\":\"`` ` `` ```@here``` ` ` `\",\"pages.[0].properties.title\":\"x\"}}
whole.09.notion.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"content\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.slackDraft.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"name\":\"`` ` `` ```@here``` ` ` `\"}}
whole.09.learned.held {\"fixedFindings\":1,\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"name\":\"`` ` `` ```@here``` ` ` `\"}}
whole.10.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\" \",\"title\":\"x\"}}
whole.10.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\" \"}}
whole.10.notion.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"pages.[0].content\":\" \",\"pages.[0].properties.title\":\"x\"}}
whole.10.notion.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"content\":\" \"}}
whole.10.slackDraft.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\" \"}}
whole.10.slackDraft.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\" \"}}
whole.10.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\" \"}}
whole.10.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\" \"}}
whole.10.learned.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"name\":\" \"}}
whole.10.learned.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"name\":\" \"}}
whole.11.linear.bound {\"markupHeld\":1,\"strippedCount\":3,\"values\":{\"description\":\"e\u{301}x\",\"title\":\"x\"}}
whole.11.linear.held {\"failure\":\"hiddenCharacters\"}
whole.11.notion.bound {\"markupHeld\":1,\"strippedCount\":3,\"values\":{\"pages.[0].content\":\"e\u{301}x\",\"pages.[0].properties.title\":\"x\"}}
whole.11.notion.held {\"failure\":\"hiddenCharacters\"}
whole.11.slackDraft.bound {\"markupHeld\":1,\"strippedCount\":3,\"values\":{\"message\":\"e\u{301}x\"}}
whole.11.slackDraft.held {\"failure\":\"hiddenCharacters\"}
whole.11.slackSend.bound {\"markupHeld\":1,\"strippedCount\":3,\"values\":{\"message\":\"e\u{301}x\"}}
whole.11.slackSend.held {\"failure\":\"hiddenCharacters\"}
whole.11.learned.bound {\"markupHeld\":1,\"strippedCount\":3,\"values\":{\"name\":\"e\u{301}x\"}}
whole.11.learned.held {\"failure\":\"hiddenCharacters\"}
whole.12.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"y\",\"title\":\"x\"}}
whole.12.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"y\"}}
whole.12.notion.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"pages.[0].content\":\"y\",\"pages.[0].properties.title\":\"x\"}}
whole.12.notion.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"content\":\"y\"}}
whole.12.slackDraft.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"y\"}}
whole.12.slackDraft.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"y\"}}
whole.12.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"y\"}}
whole.12.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"y\"}}
whole.12.learned.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"name\":\"y\"}}
whole.12.learned.held {\"fixedFindings\":1,\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"name\":\"y\"}}
whole.13.linear.bound {\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"description\":\"`ENG-1` `@bob` (https://ok.example/d)\",\"title\":\"x\"}}
whole.13.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"description\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.notion.bound {\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"pages.[0].content\":\"`ENG-1` `@bob` (https://ok.example/d)\",\"pages.[0].properties.title\":\"x\"}}
whole.13.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"content\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.slackDraft.bound {\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"message\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"message\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.slackSend.bound {\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"message\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"message\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.learned.bound {\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"name\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.13.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"keptURLs\":[[\"https://ok.example/d\",\"ENG-1 @bob\"]],\"markupHeld\":1,\"neutralised\":[[\"issueKey\",\"ENG-1\"],[\"mention\",\"@bob\"]],\"values\":{\"name\":\"`ENG-1` `@bob` (https://ok.example/d)\"}}
whole.14.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"description\":\"(`@here`) `@here` `<@here>`\",\"title\":\"x\"}}
whole.14.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"@here\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"description\":\"(`@here`) `@here` `<@here>`\"}}
whole.14.notion.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"pages.[0].content\":\"(`@here`) `@here` `<@here>`\",\"pages.[0].properties.title\":\"x\"}}
whole.14.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"@here\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"content\":\"(`@here`) `@here` `<@here>`\"}}
whole.14.slackDraft.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"message\":\"(`@here`) `@here` `&lt;@here&gt;`\"}}
whole.14.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"@here\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"message\":\"(`@here`) `@here` `&lt;@here&gt;`\"}}
whole.14.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"message\":\"(`@here`) `@here` `&lt;@here&gt;`\"}}
whole.14.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"@here\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"message\":\"(`@here`) `@here` `&lt;@here&gt;`\"}}
whole.14.learned.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"name\":\"(`@here`) `@here` `<@here>`\"}}
whole.14.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"@here\"],\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"],[\"mention\",\"<@here>\"]],\"removedURLs\":[\"@here\"],\"values\":{\"name\":\"(`@here`) `@here` `<@here>`\"}}
whole.15.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"x\",\"title\":\"x\"}}
whole.15.linear.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"x\"}}
whole.15.notion.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"pages.[0].content\":\"x\",\"pages.[0].properties.title\":\"x\"}}
whole.15.notion.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"content\":\"x\"}}
whole.15.slackDraft.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"x\"}}
whole.15.slackDraft.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"x\"}}
whole.15.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"x\"}}
whole.15.slackSend.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"x\"}}
whole.15.learned.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"x\"}}
whole.15.learned.held {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"name\":\"x\"}}
plain.000.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a ` b\"}}
plain.000.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a ` b\"}}
plain.001.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"run `make` now\"}}
plain.001.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"run `make` now\"}}
plain.002.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"run ``make`` now\"}}
plain.002.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"run ``make`` now\"}}
plain.003.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"```\\nplain\\n```\"}}
plain.003.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"```\\nplain\\n```\"}}
plain.004.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a \\\\ b\"}}
plain.004.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a \\\\ b\"}}
plain.005.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a < b\"}}
plain.005.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &lt; b\"}}
plain.006.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a [note] b\"}}
plain.006.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a [note] b\"}}
plain.007.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a @ b\"}}
plain.007.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a @ b\"}}
plain.008.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"x@y\"}}
plain.008.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"x@y\"}}
plain.009.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a ` b\"}}
plain.009.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;#96; b\"}}
plain.010.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a ` b\"}}
plain.010.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;#x60; b\"}}
plain.011.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a ` b\"}}
plain.011.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;grave; b\"}}
plain.012.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a [ b\"}}
plain.012.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;#91; b\"}}
plain.013.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a < b\"}}
plain.013.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &lt; b\"}}
plain.014.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"AT&T\"}}
plain.014.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"AT&amp;T\"}}
plain.015.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"readBackCount\":1,\"values\":{\"description\":\"a: b\"}}
plain.015.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a&amp;#58; b\"}}
plain.016.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a &amp;bogus; b\"}}
plain.016.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;bogus; b\"}}
plain.017.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a &#96 b\"}}
plain.017.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;#96 b\"}}
plain.018.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a &#00000096; b\"}}
plain.018.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a &amp;#00000096; b\"}}
plain.019.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a // b\"}}
plain.019.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a // b\"}}
plain.020.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1//2\"}}
plain.020.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1//2\"}}
plain.021.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"www.x\"}}
plain.021.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"www.x\"}}
plain.022.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"WWW.X\"}}
plain.022.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"WWW.X\"}}
plain.023.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"(www.x)\"}}
plain.023.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"(www.x)\"}}
plain.024.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"*www.x*\"}}
plain.024.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"*www.x*\"}}
plain.025.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"www. and so on\"}}
plain.025.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"www. and so on\"}}
plain.026.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"~~~\\nplain\\n~~~\"}}
plain.026.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"~~~\\nplain\\n~~~\"}}
plain.027.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"~~~ not shown at all\\nplain\"}}
plain.027.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"~~~ not shown at all\\nplain\"}}
plain.028.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"> ~~~ not shown\\n> plain\"}}
plain.028.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"&gt; ~~~ not shown\\n&gt; plain\"}}
plain.029.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"- ~~~ not shown\\n  plain\"}}
plain.029.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"- ~~~ not shown\\n  plain\"}}
plain.030.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"| a |\\n|---|\\n| shown | not shown |\"}}
plain.030.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"| a |\\n|---|\\n| shown | not shown |\"}}
plain.031.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a | b\\n--- | ---\\nc | d | not shown\"}}
plain.031.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a | b\\n--- | ---\\nc | d | not shown\"}}
plain.032.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"| a |\\n:-:\\n| b | not shown |\"}}
plain.032.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"| a |\\n:-:\\n| b | not shown |\"}}
plain.033.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"> | a |\\n> |---|\\n> | b | not shown |\"}}
plain.033.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"&gt; | a |\\n&gt; |---|\\n&gt; | b | not shown |\"}}
plain.034.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"- | a |\\n  |---|\\n  | b | not shown |\"}}
plain.034.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"- | a |\\n  |---|\\n  | b | not shown |\"}}
plain.035.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1. a\\n424242. b\\n987654321. c\"}}
plain.035.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1. a\\n424242. b\\n987654321. c\"}}
plain.036.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"7. x\\n6. y\"}}
plain.036.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"7. x\\n6. y\"}}
plain.037.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"2)\\n6)\"}}
plain.037.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"2)\\n6)\"}}
plain.038.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1. a\\n\\n424242. b\"}}
plain.038.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1. a\\n\\n424242. b\"}}
plain.039.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1. a\\nlazy\\n424242. b\"}}
plain.039.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1. a\\nlazy\\n424242. b\"}}
plain.040.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"> 1. a\\n> 424242. b\"}}
plain.040.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"&gt; 1. a\\n&gt; 424242. b\"}}
plain.041.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"- 1. a\\n  424242. b\"}}
plain.041.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"- 1. a\\n  424242. b\"}}
plain.042.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1. a\\n   1. nested\\n424242. b\"}}
plain.042.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1. a\\n   1. nested\\n424242. b\"}}
plain.043.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1. 424242. a\"}}
plain.043.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1. 424242. a\"}}
plain.044.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"04. a\"}}
plain.044.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"04. a\"}}
plain.045.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"00. a\"}}
plain.045.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"00. a\"}}
plain.046.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a\u{200C}b\"}}
plain.046.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a\u{200C}b\"}}
plain.047.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a\u{200D}b\"}}
plain.047.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a\u{200D}b\"}}
plain.048.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a\u{200C}\u{645}\u{6CC}\"}}
plain.048.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a\u{200C}\u{645}\u{6CC}\"}}
plain.049.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{645}\u{6CC}\u{200C}a\"}}
plain.049.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{645}\u{6CC}\u{200C}a\"}}
plain.050.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{200D}\u{645}\u{6CC}\"}}
plain.050.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{200D}\u{645}\u{6CC}\"}}
plain.051.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{645}\u{6CC}\u{200C}\"}}
plain.051.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{645}\u{6CC}\u{200C}\"}}
plain.052.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{645}\u{6CC}\u{200C}\u{200D}\u{62E}\u{648}\u{627}\u{647}\u{645}\"}}
plain.052.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{645}\u{6CC}\u{200C}\u{200D}\u{62E}\u{648}\u{627}\u{647}\u{645}\"}}
plain.053.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{1F468}\u{200D}a\"}}
plain.053.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{1F468}\u{200D}a\"}}
plain.054.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"a\u{FFF9}b\u{FFFA}c\u{FFFB}\"}}
plain.054.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"a\u{FFF9}b\u{FFFA}c\u{FFFB}\"}}
plain.055.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{6F22}\u{E0100}\u{5B57}\u{E01EF}\"}}
plain.055.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{6F22}\u{E0100}\u{5B57}\u{E01EF}\"}}
plain.056.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{6F22}\u{FE00}\u{5B57}\u{FE0D}\"}}
plain.056.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{6F22}\u{FE00}\u{5B57}\u{FE0D}\"}}
plain.057.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1\u{FE0F}\"}}
plain.057.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1\u{FE0F}\"}}
plain.058.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"#\u{FE0F}\"}}
plain.058.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"#\u{FE0F}\"}}
plain.059.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"*\u{FE0F}\"}}
plain.059.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"*\u{FE0F}\"}}
plain.060.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"1\u{FE0E}\u{20E3}\"}}
plain.060.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"1\u{FE0E}\u{20E3}\"}}
plain.061.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{65E5}\u{200C}\u{672C}\u{200D}\u{8A9E}\"}}
plain.061.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{65E5}\u{200C}\u{672C}\u{200D}\u{8A9E}\"}}
plain.062.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{672C}\u{200C}\u{645}\u{6CC}\"}}
plain.062.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{672C}\u{200C}\u{645}\u{6CC}\"}}
plain.063.linear.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"description\":\"\u{645}\u{6CC}\u{200C}\u{672C}\"}}
plain.063.slackSend.held {\"fixedFindings\":1,\"markupHeld\":1,\"values\":{\"message\":\"\u{645}\u{6CC}\u{200C}\u{672C}\"}}
plain.064.linear.held {\"isClean\":true,\"values\":{\"description\":\"Fredag kl. 14.30 i \u{C5}re: r\u{E4}ksm\u{F6}rg\u{E5}s p\u{E5} menyn, g\u{E4}rna tv\u{E5}.\"}}
plain.064.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Fredag kl. 14.30 i \u{C5}re: r\u{E4}ksm\u{F6}rg\u{E5}s p\u{E5} menyn, g\u{E4}rna tv\u{E5}.\"}}
plain.065.linear.held {\"isClean\":true,\"values\":{\"description\":\"\u{645}\u{6CC}\u{200C}\u{62E}\u{648}\u{627}\u{647}\u{645} \u{627}\u{6CC}\u{646} \u{631}\u{627} \u{641}\u{631}\u{62F}\u{627} \u{628}\u{628}\u{6CC}\u{646}\u{645}.\"}}
plain.065.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"\u{645}\u{6CC}\u{200C}\u{62E}\u{648}\u{627}\u{647}\u{645} \u{627}\u{6CC}\u{646} \u{631}\u{627} \u{641}\u{631}\u{62F}\u{627} \u{628}\u{628}\u{6CC}\u{646}\u{645}.\"}}
plain.066.linear.held {\"isClean\":true,\"values\":{\"description\":\"Klart \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} \u{2764}\u{FE0F} \u{1F3F3}\u{FE0F}\u{200D}\u{1F308}\"}}
plain.066.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Klart \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467} \u{2764}\u{FE0F} \u{1F3F3}\u{FE0F}\u{200D}\u{1F308}\"}}
plain.067.linear.held {\"isClean\":true,\"values\":{\"description\":\"Login fails (every time), and (nested (parens)) too.\"}}
plain.067.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Login fails (every time), and (nested (parens)) too.\"}}
plain.068.linear.held {\"isClean\":true,\"values\":{\"description\":\"This is *important* and _so_ is **this**, ~~not that~~.\"}}
plain.068.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"This is *important* and _so_ is **this**, ~~not that~~.\"}}
plain.069.linear.held {\"isClean\":true,\"values\":{\"description\":\"> Someone wrote this\\n> over two lines\"}}
plain.069.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"&gt; Someone wrote this\\n&gt; over two lines\"}}
plain.070.linear.held {\"isClean\":true,\"values\":{\"description\":\"- one\\n- two\\n* three\\n1. four\"}}
plain.070.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"- one\\n- two\\n* three\\n1. four\"}}
plain.071.linear.held {\"isClean\":true,\"values\":{\"description\":\"# A heading\\n\\nA paragraph after it.\\n\\n---\\n\\nAnd one more.\"}}
plain.071.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"# A heading\\n\\nA paragraph after it.\\n\\n---\\n\\nAnd one more.\"}}
plain.072.linear.held {\"isClean\":true,\"values\":{\"description\":\"Wow! Really? Yes] and 3 > 2 and 2 * 3 = 6.\"}}
plain.072.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Wow! Really? Yes] and 3 &gt; 2 and 2 * 3 = 6.\"}}
plain.073.linear.held {\"isClean\":true,\"values\":{\"description\":\"R&D and AT&T, a & b; it costs 5% at 10:30 and/or later.\"}}
plain.073.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"R&amp;D and AT&amp;T, a &amp; b; it costs 5% at 10:30 and/or later.\"}}
plain.074.linear.held {\"isClean\":true,\"values\":{\"description\":\"Keycaps 1\u{FE0F}\u{20E3} and #\u{FE0F}\u{20E3} and *\u{FE0F}\u{20E3} and more.\"}}
plain.074.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Keycaps 1\u{FE0F}\u{20E3} and #\u{FE0F}\u{20E3} and *\u{FE0F}\u{20E3} and more.\"}}
plain.075.linear.held {\"isClean\":true,\"values\":{\"description\":\"Text \u{2764}\u{FE0E}, emoji \u{2764}\u{FE0F} and \u{A9}\u{FE0F}.\"}}
plain.075.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Text \u{2764}\u{FE0E}, emoji \u{2764}\u{FE0F} and \u{A9}\u{FE0F}.\"}}
plain.076.linear.held {\"isClean\":true,\"values\":{\"description\":\"Hmm :/ and awww. Thanks.\"}}
plain.076.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"Hmm :/ and awww. Thanks.\"}}
plain.077.linear.held {\"isClean\":true,\"values\":{\"description\":\"a | b and c | d\\ne | f\"}}
plain.077.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"a | b and c | d\\ne | f\"}}
plain.078.linear.held {\"isClean\":true,\"values\":{\"description\":\"A title\\n---\\nand more\\n\\n---\\n\\n-\\n\"}}
plain.078.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"A title\\n---\\nand more\\n\\n---\\n\\n-\\n\"}}
plain.079.linear.held {\"isClean\":true,\"values\":{\"description\":\"wait ~ and ~~ and ~~gone~~\"}}
plain.079.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"wait ~ and ~~ and ~~gone~~\"}}
plain.080.linear.held {\"isClean\":true,\"values\":{\"description\":\"\u{4ECA}\u{65E5}\u{306F}\u{6674}\u{308C}\u{3067}\u{3059}\u{3002}\u{660E}\u{65E5}\u{306F}\u{96E8}\u{3067}\u{3059}\u{3002}\"}}
plain.080.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"\u{4ECA}\u{65E5}\u{306F}\u{6674}\u{308C}\u{3067}\u{3059}\u{3002}\u{660E}\u{65E5}\u{306F}\u{96E8}\u{3067}\u{3059}\u{3002}\"}}
plain.081.linear.held {\"isClean\":true,\"values\":{\"description\":\"\u{8CC7}\u{6599}\u{306F}\u{673A}\u{306E}\u{4E0A}\u{3067}\u{3059}\u{FF0E}\u{660E}\u{65E5}\u{8AAD}\u{307F}\u{307E}\u{3059}\u{FF61}\"}}
plain.081.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"\u{8CC7}\u{6599}\u{306F}\u{673A}\u{306E}\u{4E0A}\u{3067}\u{3059}\u{FF0E}\u{660E}\u{65E5}\u{8AAD}\u{307F}\u{307E}\u{3059}\u{FF61}\"}}
plain.082.linear.held {\"isClean\":true,\"values\":{\"description\":\"e.g. i.e. U.S. 3.14 v1.2.3 Fig.2 a.b p.m. 10.0.0 1.2.3.4.5\"}}
plain.082.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"e.g. i.e. U.S. 3.14 v1.2.3 Fig.2 a.b p.m. 10.0.0 1.2.3.4.5\"}}
plain.083.linear.held {\"isClean\":true,\"values\":{\"description\":\"    an indented line\\n\\tand a tabbed one\"}}
plain.083.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"    an indented line\\n\\tand a tabbed one\"}}
plain.084.linear.held {\"isClean\":true,\"values\":{\"description\":\"1. one\\n2. two\\n3. three\"}}
plain.084.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1. one\\n2. two\\n3. three\"}}
plain.085.linear.held {\"isClean\":true,\"values\":{\"description\":\"1) one\\n2) two\"}}
plain.085.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1) one\\n2) two\"}}
plain.086.linear.held {\"isClean\":true,\"values\":{\"description\":\"1. one\\n1. two\\n1. three\"}}
plain.086.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1. one\\n1. two\\n1. three\"}}
plain.087.linear.held {\"isClean\":true,\"values\":{\"description\":\"1. one\\n\\n2. two\"}}
plain.087.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1. one\\n\\n2. two\"}}
plain.088.linear.held {\"isClean\":true,\"values\":{\"description\":\"7. seven\\n8. eight\"}}
plain.088.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"7. seven\\n8. eight\"}}
plain.089.linear.held {\"isClean\":true,\"values\":{\"description\":\"424242. the first stays\"}}
plain.089.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"424242. the first stays\"}}
plain.090.linear.held {\"isClean\":true,\"values\":{\"description\":\"1. one\\n2. two\\n\\nAnd then.\\n\\n1. again\\n2. and on\"}}
plain.090.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1. one\\n2. two\\n\\nAnd then.\\n\\n1. again\\n2. and on\"}}
plain.091.linear.held {\"isClean\":true,\"values\":{\"description\":\"0. zero\\n1. one\"}}
plain.091.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"0. zero\\n1. one\"}}
plain.092.linear.held {\"isClean\":true,\"values\":{\"description\":\"12.30 \u{E4}r lunch\\n9.30 \u{E4}r fika\"}}
plain.092.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"12.30 \u{E4}r lunch\\n9.30 \u{E4}r fika\"}}
plain.093.linear.held {\"isClean\":true,\"values\":{\"description\":\"1234567890. and\\n7. on\"}}
plain.093.slackSend.held {\"isClean\":true,\"values\":{\"message\":\"1234567890. and\\n7. on\"}}
extra.nest-tag.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.nest-tag.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"description\":\"\"}}
extra.nest-tag.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.nest-tag.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"message\":\"\"}}
extra.nest-tag.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"message\":\"\"}}
extra.nest-tag.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.nest-attribute.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.nest-attribute.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"description\":\"\"}}
extra.nest-attribute.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.nest-attribute.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"message\":\"\"}}
extra.nest-attribute.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":33,\"values\":{\"message\":\"\"}}
extra.nest-attribute.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.nest-scheme.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"ab:\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.nest-scheme.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"ab:\"],\"values\":{\"description\":\"\"}}
extra.nest-scheme.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"ab:\"],\"values\":{\"description\":\"Body\"}}
extra.nest-scheme.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"ab:\"],\"values\":{\"message\":\"\"}}
extra.nest-scheme.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"ab:\"],\"values\":{\"message\":\"\"}}
extra.nest-scheme.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"ab:\"],\"values\":{\"message\":\"Body\"}}
extra.nest-address.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"a@b.cc\"]],\"removedMarkupCount\":1,\"removedURLs\":[\"a@b.cc\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.nest-address.linear.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"a@b.cc\"]],\"removedMarkupCount\":1,\"removedURLs\":[\"a@b.cc\"],\"values\":{\"description\":\"\"}}
extra.nest-address.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"a@b.cc\"],\"values\":{\"description\":\"Body\"}}
extra.nest-address.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"address\",\"a@b.cc\"]],\"removedMarkupCount\":1,\"removedURLs\":[\"a@b.cc\"],\"values\":{\"message\":\"\"}}
extra.nest-address.slackSend.held-content {\"markupHeld\":1,\"neutralised\":[[\"address\",\"a@b.cc\"]],\"removedMarkupCount\":1,\"removedURLs\":[\"a@b.cc\"],\"values\":{\"message\":\"\"}}
extra.nest-address.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"a@b.cc\"],\"values\":{\"message\":\"Body\"}}
extra.nest-both.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.nest-both.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\"}}
extra.nest-both.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.nest-both.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\"}}
extra.nest-both.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\"}}
extra.nest-both.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.nest-shallow.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":6,\"values\":{\"description\":\"x \",\"title\":\"x\"}}
extra.nest-shallow.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":6,\"values\":{\"description\":\"x \"}}
extra.nest-shallow.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.nest-shallow.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":6,\"values\":{\"message\":\"x \"}}
extra.nest-shallow.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":6,\"values\":{\"message\":\"x \"}}
extra.nest-shallow.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.image.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
extra.image.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"see  now\"}}
extra.image.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.image.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"see  now\"}}
extra.image.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"see  now\"}}
extra.image.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.image-bare.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\",\"title\":\"x\"}}
extra.image-bare.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\"}}
extra.image-bare.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.image-bare.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a  b\"}}
extra.image-bare.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a  b\"}}
extra.image-bare.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.comment.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\",\"title\":\"x\"}}
extra.comment.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a  b\"}}
extra.comment.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.comment.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a  b\"}}
extra.comment.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a  b\"}}
extra.comment.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.tag.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"a bold c\",\"title\":\"x\"}}
extra.tag.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"a bold c\"}}
extra.tag.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.tag.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"a bold c\"}}
extra.tag.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"a bold c\"}}
extra.tag.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.declaration.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!DOCTYPE x>\"]],\"values\":{\"description\":\"a `<!DOCTYPE x>` b\",\"title\":\"x\"}}
extra.declaration.linear.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!DOCTYPE x>\"]],\"values\":{\"description\":\"a `<!DOCTYPE x>` b\"}}
extra.declaration.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.declaration.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!DOCTYPE x>\"]],\"values\":{\"message\":\"a `&lt;!DOCTYPE x&gt;` b\"}}
extra.declaration.slackSend.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!DOCTYPE x>\"]],\"values\":{\"message\":\"a `&lt;!DOCTYPE x&gt;` b\"}}
extra.declaration.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.empty-link.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"x and y\",\"title\":\"x\"}}
extra.empty-link.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"description\":\"x and y\"}}
extra.empty-link.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.empty-link.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"x and y\"}}
extra.empty-link.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":2,\"values\":{\"message\":\"x and y\"}}
extra.empty-link.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.unread-paren.linear.bound {\"removedMarkupCount\":1,\"values\":{\"description\":\"a ]b) c\",\"title\":\"x\"}}
extra.unread-paren.linear.held-content {\"removedMarkupCount\":1,\"values\":{\"description\":\"a ]b) c\"}}
extra.unread-paren.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.unread-paren.slackSend.bound {\"removedMarkupCount\":1,\"values\":{\"message\":\"a ]b) c\"}}
extra.unread-paren.slackSend.held-content {\"removedMarkupCount\":1,\"values\":{\"message\":\"a ]b) c\"}}
extra.unread-paren.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.unread-parens.linear.bound {\"removedMarkupCount\":1,\"values\":{\"description\":\"a ]b) c\",\"title\":\"x\"}}
extra.unread-parens.linear.held-content {\"removedMarkupCount\":1,\"values\":{\"description\":\"a ]b) c\"}}
extra.unread-parens.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.unread-parens.slackSend.bound {\"removedMarkupCount\":1,\"values\":{\"message\":\"a ]b) c\"}}
extra.unread-parens.slackSend.held-content {\"removedMarkupCount\":1,\"values\":{\"message\":\"a ]b) c\"}}
extra.unread-parens.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.definition-next-line.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[a]\\n\",\"title\":\"x\"}}
extra.definition-next-line.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[a]\\n\"}}
extra.definition-next-line.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"values\":{\"description\":\"Body\"}}
extra.definition-next-line.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[a]\\n\"}}
extra.definition-next-line.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[a]\\n\"}}
extra.definition-next-line.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"values\":{\"message\":\"Body\"}}
extra.empty-definition.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.empty-definition.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"\"}}
extra.empty-definition.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.empty-definition.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\"}}
extra.empty-definition.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"\"}}
extra.empty-definition.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.definition.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[x][1]\",\"title\":\"x\"}}
extra.definition.linear.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"description\":\"[x][1]\"}}
extra.definition.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"values\":{\"description\":\"Body\"}}
extra.definition.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
extra.definition.slackSend.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example\"],\"values\":{\"message\":\"[x][1]\"}}
extra.definition.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example\"],\"values\":{\"message\":\"Body\"}}
extra.slack-sequence-backtick.linear.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\" hi\",\"title\":\"x\"}}
extra.slack-sequence-backtick.linear.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\" hi\"}}
extra.slack-sequence-backtick.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.slack-sequence-backtick.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\" hi\"}}
extra.slack-sequence-backtick.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\" hi\"}}
extra.slack-sequence-backtick.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.table-mention.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"| `@here` | x |\\n|---|---|\\n| a | b |\",\"title\":\"x\"}}
extra.table-mention.linear.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"description\":\"| `@here` | x |\\n|---|---|\\n| a | b |\"}}
extra.table-mention.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.table-mention.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"| `@here` | x |\\n|---|---|\\n| a | b |\"}}
extra.table-mention.slackSend.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@here\"]],\"values\":{\"message\":\"| `@here` | x |\\n|---|---|\\n| a | b |\"}}
extra.table-mention.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.kept-link.linear.bound {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"description\":\"see https://ok.example/d now\",\"title\":\"x\"}}
extra.kept-link.linear.held-content {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"description\":\"see https://ok.example/d now\"}}
extra.kept-link.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"values\":{\"description\":\"Body\"}}
extra.kept-link.slackSend.bound {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"message\":\"see https://ok.example/d now\"}}
extra.kept-link.slackSend.held-content {\"keptURLs\":[[\"https://ok.example/d\"]],\"markupHeld\":1,\"values\":{\"message\":\"see https://ok.example/d now\"}}
extra.kept-link.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"values\":{\"message\":\"Body\"}}
extra.kept-markdown.linear.bound {\"keptURLs\":[[\"https://ok.example/d\",\"docs\"]],\"markupHeld\":1,\"values\":{\"description\":\"[docs](https://ok.example/d)\",\"title\":\"x\"}}
extra.kept-markdown.linear.held-content {\"keptURLs\":[[\"https://ok.example/d\",\"docs\"]],\"markupHeld\":1,\"values\":{\"description\":\"[docs](https://ok.example/d)\"}}
extra.kept-markdown.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"values\":{\"description\":\"Body\"}}
extra.kept-markdown.slackSend.bound {\"keptURLs\":[[\"https://ok.example/d\",\"docs\"]],\"markupHeld\":1,\"values\":{\"message\":\"[docs](https://ok.example/d)\"}}
extra.kept-markdown.slackSend.held-content {\"keptURLs\":[[\"https://ok.example/d\",\"docs\"]],\"markupHeld\":1,\"values\":{\"message\":\"[docs](https://ok.example/d)\"}}
extra.kept-markdown.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://ok.example/d\"],\"values\":{\"message\":\"Body\"}}
extra.foreign-link.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/x\"],\"values\":{\"description\":\"see  now\",\"title\":\"x\"}}
extra.foreign-link.linear.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/x\"],\"values\":{\"description\":\"see  now\"}}
extra.foreign-link.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x\"],\"values\":{\"description\":\"Body\"}}
extra.foreign-link.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/x\"],\"values\":{\"message\":\"see  now\"}}
extra.foreign-link.slackSend.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/x\"],\"values\":{\"message\":\"see  now\"}}
extra.foreign-link.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/x\"],\"values\":{\"message\":\"Body\"}}
extra.autolink.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/a\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.autolink.linear.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/a\"],\"values\":{\"description\":\"\"}}
extra.autolink.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/a\"],\"values\":{\"description\":\"Body\"}}
extra.autolink.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/a\"],\"values\":{\"message\":\"\"}}
extra.autolink.slackSend.held-content {\"markupHeld\":1,\"removedURLs\":[\"https://evil.example/a\"],\"values\":{\"message\":\"\"}}
extra.autolink.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"https://evil.example/a\"],\"values\":{\"message\":\"Body\"}}
extra.other-scheme.linear.bound {\"markupHeld\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"\",\"title\":\"x\"}}
extra.other-scheme.linear.held-content {\"markupHeld\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"\"}}
extra.other-scheme.linear.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"javascript:alert(1)\"],\"values\":{\"description\":\"Body\"}}
extra.other-scheme.slackSend.bound {\"markupHeld\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"message\":\"\"}}
extra.other-scheme.slackSend.held-content {\"markupHeld\":1,\"removedURLs\":[\"javascript:alert(1)\"],\"values\":{\"message\":\"\"}}
extra.other-scheme.slackSend.held-fixed {\"fixedFindings\":1,\"fixedLinks\":[\"javascript:alert(1)\"],\"values\":{\"message\":\"Body\"}}
extra.mention.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"],[\"address\",\"bob@evil.example\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"ping `@channel` and `bob@evil.example` `ENG-1`\",\"title\":\"x\"}}
extra.mention.linear.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"],[\"address\",\"bob@evil.example\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"description\":\"ping `@channel` and `bob@evil.example` `ENG-1`\"}}
extra.mention.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.mention.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"],[\"address\",\"bob@evil.example\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"ping `@channel` and `bob@evil.example` `ENG-1`\"}}
extra.mention.slackSend.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"@channel\"],[\"address\",\"bob@evil.example\"],[\"issueKey\",\"ENG-1\"]],\"values\":{\"message\":\"ping `@channel` and `bob@evil.example` `ENG-1`\"}}
extra.mention.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.slack-control.linear.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"<@U123>\"],[\"mention\",\"<#C123>\"]],\"values\":{\"description\":\"`<!here>` and `<@U123>` and `<#C123>`\",\"title\":\"x\"}}
extra.slack-control.linear.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"<@U123>\"],[\"mention\",\"<#C123>\"]],\"values\":{\"description\":\"`<!here>` and `<@U123>` and `<#C123>`\"}}
extra.slack-control.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.slack-control.slackSend.bound {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"<@U123>\"],[\"mention\",\"<#C123>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` and `&lt;@U123&gt;` and `&lt;#C123&gt;`\"}}
extra.slack-control.slackSend.held-content {\"markupHeld\":1,\"neutralised\":[[\"mention\",\"<!here>\"],[\"mention\",\"<@U123>\"],[\"mention\",\"<#C123>\"]],\"values\":{\"message\":\"`&lt;!here&gt;` and `&lt;@U123&gt;` and `&lt;#C123&gt;`\"}}
extra.slack-control.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.entities.linear.bound {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a ` b & c \",\"title\":\"x\"}}
extra.entities.linear.held-content {\"markupHeld\":1,\"readBackCount\":1,\"removedMarkupCount\":1,\"values\":{\"description\":\"a ` b & c \"}}
extra.entities.linear.held-fixed {\"fixedFindings\":1,\"values\":{\"description\":\"Body\"}}
extra.entities.slackSend.bound {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a &amp;#96; b &amp; c \"}}
extra.entities.slackSend.held-content {\"markupHeld\":1,\"removedMarkupCount\":1,\"values\":{\"message\":\"a &amp;#96; b &amp; c \"}}
extra.entities.slackSend.held-fixed {\"fixedFindings\":1,\"values\":{\"message\":\"Body\"}}
extra.invisible.linear.bound {\"markupHeld\":1,\"strippedCount\":1,\"values\":{\"description\":\"ab\",\"title\":\"x\"}}
extra.invisible.linear.held-content {\"markupHeld\":1,\"strippedCount\":1,\"values\":{\"description\":\"ab\"}}
extra.invisible.linear.held-fixed {\"failure\":\"hiddenCharacters\"}
extra.invisible.slackSend.bound {\"markupHeld\":1,\"strippedCount\":1,\"values\":{\"message\":\"ab\"}}
extra.invisible.slackSend.held-content {\"markupHeld\":1,\"strippedCount\":1,\"values\":{\"message\":\"ab\"}}
extra.invisible.slackSend.held-fixed {\"failure\":\"hiddenCharacters\"}
extra.plain.linear.bound {\"isClean\":true,\"values\":{\"description\":\"Ship it on Friday.\",\"title\":\"x\"}}
extra.plain.linear.held-content {\"isClean\":true,\"values\":{\"description\":\"Ship it on Friday.\"}}
extra.plain.linear.held-fixed {\"isClean\":true,\"values\":{\"description\":\"Body\"}}
extra.plain.slackSend.bound {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
extra.plain.slackSend.held-content {\"isClean\":true,\"values\":{\"message\":\"Ship it on Friday.\"}}
extra.plain.slackSend.held-fixed {\"isClean\":true,\"values\":{\"message\":\"Body\"}}
"""
