# ExCpim

A codec for a complete [RFC 3862](https://www.rfc-editor.org/rfc/rfc3862.html)
`message/cpim` body. Feed it the reassembled message, not a TCP read or an
individual MSRP chunk. The enclosing protocol determines the body length.

```elixir
alias ExCpim.{Headers, Message}

message = %Message{
  headers: [
    {"From", "<im:alice@example.net>"},
    {"Subject", "Hello"},
    {"Subject", [{"lang", "fr"}], "Bonjour"}
  ],
  content_headers: [{"Content-Type", "text/plain; charset=utf-8"}],
  body: "Hello, World!"
}

{:ok, data} = ExCpim.encode(message)
{:ok, decoded} = ExCpim.decode(IO.iodata_to_binary(data))
["Hello", "Bonjour"] = Headers.all(decoded.headers, "Subject")
"text/plain; charset=utf-8" = Message.get_content_header(decoded, "content-type")
```

## Header rules

- CPIM metadata is **case-sensitive** and single-line. Names, order, repeats
  and UTF-8 text are preserved. Use `"imdn.Message-ID"` with its exact case.
  Ordinary fields are pairs. Parameters use `{name, parameters, value}`,
  e.g. the French subject above encodes as `Subject:;lang=fr Bonjour`.
  Values and parameter tokens use their wire spelling, including quotes and
  backslash escapes. The codec does not interpret extension semantics.
- The encapsulated MIME headers are case-insensitive and allow folded lines.
  Supply a single Content-Type. Decoding unfolds fields for lookups while
  retaining noncanonical spacing for byte-exact re-encoding of untouched
  messages. Keep the original bytes when forwarding a signed envelope.
- `ExCpim.MediaType` parses tokens and quoted parameters. `ExCpim.Multipart`
  reads a single multipart level, ignoring the preamble and epilogue. Choose
  a boundary absent from all parts. It does not decode transfer encodings.

Run `mix test` here. The [CPIM tests](test/ex_cpim/rfc3862_test.exs)
include the §5.1 wire example and malformed inputs. The
[MIME tests](test/ex_cpim/rfc2046_test.exs) cover selected
[RFC 2045 §5.1](https://www.rfc-editor.org/rfc/rfc2045.html#section-5.1) and
[RFC 2046 §5.1.1](https://www.rfc-editor.org/rfc/rfc2046.html#section-5.1.1)
cases. This is a codec, not a full MIME processor. Namespace resolution,
Require enforcement, signature verification and GSMA schema validation belong
to the application.
