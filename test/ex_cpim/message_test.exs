defmodule ExCpim.MessageTest do
  use ExUnit.Case, async: true

  alias ExCpim.Message

  @plain_text IO.iodata_to_binary([
                "From: <sip:anonymous@anonymous.invalid>\r\n",
                "To: <sip:anonymous@anonymous.invalid>\r\n",
                "NS: imdn <urn:ietf:params:imdn>\r\n",
                "imdn.Message-ID: hello-0001\r\n",
                "\r\n",
                "Content-Type: text/plain;charset=UTF-8\r\n",
                "Content-Length: 13\r\n",
                "\r\n",
                "Hello, World!"
              ])

  test "decodes and encodes a CPIM plain-text message" do
    assert {:ok, message} = Message.decode(@plain_text)

    assert message.headers == [
             {"From", "<sip:anonymous@anonymous.invalid>"},
             {"To", "<sip:anonymous@anonymous.invalid>"},
             {"NS", "imdn <urn:ietf:params:imdn>"},
             {"imdn.Message-ID", "hello-0001"}
           ]

    assert Message.get_content_header(message, "content-type") == "text/plain;charset=UTF-8"
    assert message.body == "Hello, World!"

    assert {:ok, encoded} = Message.encode(message)
    assert IO.iodata_to_binary(encoded) == @plain_text
  end

  test "unfolds MIME continuation lines and rejects incomplete messages" do
    blob = "Subject: First\r\n\r\nContent-Type: text/plain;\r\n charset=utf-8\r\n\r\nHi"

    assert {:ok, message} = Message.decode(blob)
    assert Message.get_header(message, "Subject") == "First"
    assert Message.get_content_header(message, "content-type") == "text/plain; charset=utf-8"

    assert {:error, :missing_header_terminator} =
             Message.decode("From: <sip:alice@example.net>\r\n")
  end
end
