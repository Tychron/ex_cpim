defmodule ExCpim.RFC2046Test do
  use ExUnit.Case, async: true
  alias ExCpim.{MediaType, Multipart}
  alias ExCpim.Multipart.Part

  test "§5.1.1: preamble, implicit and explicit types, transport padding and epilogue" do
    assert {:ok, type} = MediaType.parse(~s(Multipart/Mixed; Boundary="simple boundary"))

    wire =
      "ignore this preamble\r\n--simple boundary \t\r\n\r\none\r\n" <>
        "--simple boundary\r\nContent-Type: text/plain\r\n\r\ntwo\r\n\r\n" <>
        "--simple boundary--\t\r\nignore this epilogue"

    assert {:ok, %Multipart{parts: [one, two]}} = Multipart.decode(type, wire)
    assert one == %Part{headers: [], body: "one"}
    assert two == %Part{headers: [{"Content-Type", "text/plain"}], body: "two\r\n"}
  end

  test "§5.1.1: refuse ambiguous boundaries and incomplete parts; keep binary data" do
    assert {:ok, type} = MediaType.parse("multipart/mixed; boundary=abc")
    body = <<0, 255, "\r\n--abcXYZ\r\nend">>

    assert {:ok, %Multipart{parts: [%Part{body: ^body}]}} =
             Multipart.decode(type, "--abc\r\n\r\n" <> body <> "\r\n--abc--")

    for wire <- ["--abc--", "--abc\r\n\r\nbad\r\n--abc--junk", "--abc\r\n\r\nbad"] do
      assert {:error, _} = Multipart.decode(type, wire)
    end

    for boundary <- ["", "a ", "a;b", "a\r\n", String.duplicate("a", 71)] do
      assert {:error, _} = Multipart.encode(%Multipart{boundary: boundary, parts: [%Part{}]})

      assert {:error, _} =
               Multipart.from_media_type(%{type | parameters: [{"boundary", boundary}]})
    end

    for body <- ["--abc", "first\r\n--abc--\r\nsecond", "--abc-suffix"] do
      assert {:error, :multipart_boundary_collision} =
               Multipart.encode(%Multipart{boundary: "abc", parts: [%Part{body: body}]})
    end
  end

  test "RFC 2045 §5.1: quoted parameters may contain semicolons, escaped quotes and backslashes" do
    wire = ~S(text/plain; name="café; a\"b\\c"; charset=utf-8)
    assert {:ok, type} = MediaType.parse(wire)
    assert MediaType.get_parameter(type, "Name") == ~S(café; a"b\c)
    assert {:ok, ^wire} = MediaType.encode(type)

    for bad <- ["x/y; foo=\"open", "x/y; foo=bad value", "x/y; foo=\"hi\"oops", "x/y;\r\n foo=y"] do
      assert {:error, _} = MediaType.parse(bad)
    end
  end
end
