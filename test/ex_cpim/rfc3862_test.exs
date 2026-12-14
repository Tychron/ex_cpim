defmodule ExCpim.RFC3862Test do
  use ExUnit.Case, async: true

  alias ExCpim.{Headers, Message}

  # RFC 3862 §5.1. The m:/s:/h:/e: labels and outer MIME wrapper
  # are explanatory, not bytes within the message/cpim entity.
  @example [
             "From: MR SANDERS <im:piglet@100akerwood.com>",
             "To: Depressed Donkey <im:eeyore@100akerwood.com>",
             "DateTime: 2000-12-13T13:40:00-08:00",
             "Subject: the weather will be fine today",
             "Subject:;lang=fr beau temps prevu pour aujourd'hui",
             "NS: MyFeatures <mid:MessageFeatures@id.foo.com>",
             "Require: MyFeatures.VitalMessageOption",
             "MyFeatures.VitalMessageOption: Confirmation-requested",
             "MyFeatures.WackyMessageOption: Use-silly-font",
             "",
             "Content-type: text/xml; charset=utf-8",
             "Content-ID: <1234567890@foo.com>",
             "",
             "<body>",
             "Here is the text of my message.",
             "</body>"
           ]
           |> Enum.join("\r\n")

  test "§5.1: preserve repeated, parameterised and namespaced headers byte for byte" do
    assert {:ok, message} = ExCpim.decode(@example)
    assert {"Subject", [{"lang", "fr"}], "beau temps prevu pour aujourd'hui"} in message.headers

    assert Headers.all(message.headers, "Subject") ==
             ["the weather will be fine today", "beau temps prevu pour aujourd'hui"]

    assert Message.get_header(message, "MyFeatures.VitalMessageOption") ==
             "Confirmation-requested"

    assert Message.get_content_header(message, "CONTENT-TYPE") == "text/xml; charset=utf-8"
    assert {:ok, data} = ExCpim.encode(message)
    assert IO.iodata_to_binary(data) == @example
  end

  test "§§2.2–2.4: match CPIM names exactly and MIME names case-insensitively" do
    blob =
      "From: <im:alice@example.org>\r\nfrom: second\r\n\r\nContent-Type: text/plain\r\n\r\nhi"

    assert {:ok, m} = Message.decode(blob)
    assert Message.get_header(m, "from") == "second"
    assert Message.get_header(m, "FROM") == nil

    assert Message.put_header(m, "from", "changed").headers ==
             [{"From", "<im:alice@example.org>"}, {"from", "changed"}]

    assert Message.put_content_header(m, "content-type", "text/xml").content_headers ==
             [{"content-type", "text/xml"}]
  end

  test "§§2.3, 3.6: keep quoted parameter spelling, escaped text, UTF-8 and arbitrary body bytes" do
    params = ~S(;lang=en;note="x\"; y")
    text = "東京\\n\\u0001"

    wire =
      "Subject:" <>
        params <>
        " " <>
        text <> "\r\n\r\nContent-Type: application/octet-stream\r\n\r\n" <> <<0, 255, 13, 10>>

    assert {:ok, m} = ExCpim.decode(wire)
    assert [{"Subject", [{"lang", "en"}, {"note", ~S("x\"; y")}], ^text}] = m.headers
    assert m.body == <<0, 255, 13, 10>>
    assert {:ok, data} = ExCpim.encode(m)
    assert IO.iodata_to_binary(data) == wire
    changed = Message.put_header(m, "Subject", "new")
    assert {:ok, data} = ExCpim.encode(changed)
    assert IO.iodata_to_binary(data) == String.replace(wire, text, "new")
  end

  test "§§2.2, 3.6: reject folds, control bytes, invalid names and malformed parameters" do
    for line <- [
          "Subject: title\r\n folded",
          "name:missing-space",
          " From: invalid",
          "Subject:  extra space",
          "Bad Name: value",
          "a.b.c: value",
          "Subject:;lang=en",
          "Subject:;lang= missing",
          "Subject:;lang=en_US bad",
          "Subject:;lang=\"en\" bad",
          "Subject:;lang=en- bad",
          "Subject:;p=\"unclosed value",
          "Subject: trailer ",
          "Subject: x\ty",
          "Subject: bad\nline",
          "Subject: " <> <<255>>
        ] do
      assert {:error, _} = ExCpim.decode(line <> "\r\n\r\nContent-Type: text/plain\r\n\r\nhi")
    end

    for h <- [{"Bad:Name", "ok"}, {"Subject", "bad\r\nx: y"}, {"Subject", [{"p", "a b"}], "x"}] do
      assert {:error, _} =
               ExCpim.encode(%Message{
                 headers: [h],
                 content_headers: [{"Content-Type", "text/plain"}]
               })
    end
  end

  test "§6: preserve MIME folding and spacing unless the content headers change" do
    wire = "\r\nContent-Type:text/plain;\r\n\tcharset=utf-8\r\nX:  extra space\r\n\r\n" <> <<255>>
    assert {:ok, message} = ExCpim.decode(wire)
    assert Message.get_content_header(message, "Content-Type") == "text/plain;\tcharset=utf-8"
    assert {:ok, data} = ExCpim.encode(message)
    assert IO.iodata_to_binary(data) == wire
    modified = %{message | content_headers: [{"Content-Type", "application/octet-stream"}]}
    assert {:ok, data} = ExCpim.encode(modified)

    assert IO.iodata_to_binary(data) ==
             "\r\nContent-Type: application/octet-stream\r\n\r\n" <> <<255>>
  end

  test "reject invalid MIME blocks including bare newlines inside a fold" do
    for block <- [
          "Content-Type: text",
          "Content-Type: text/plain\r\nContent-type: text/xml",
          "Content-Type: text/plain\r\n bad\nother",
          "Content-Type: x/y\r\nX: " <> <<0>>
        ] do
      assert {:error, _} = ExCpim.decode("\r\n" <> block <> "\r\n\r\nbody")
    end
  end

  test "§2.4: require a MIME Content-Type even with zero metadata headers" do
    assert {:ok, m} = ExCpim.decode("\r\nContent-Type: text/plain\r\n\r\n")
    assert m.headers == []
    assert m.body == ""
    assert {:error, :missing_content_type} = ExCpim.decode("Subject: hi\r\n\r\nX: y\r\n\r\nhi")
    assert {:error, :missing_content_type} = ExCpim.encode(%Message{})
  end
end
