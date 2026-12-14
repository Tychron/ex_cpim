defmodule ExCpim.MultipartTest do
  use ExUnit.Case, async: true

  alias ExCpim.MediaType
  alias ExCpim.Multipart
  alias ExCpim.Multipart.Part

  test "round trips an RCS rich-card body with a suggested chip list" do
    multipart = %Multipart{
      boundary: "rcs-boundary",
      parts: [
        %Part{
          headers: [
            {"Content-Type", "application/vnd.gsma.botmessage.v1.0+json"},
            {"Content-Disposition", "inline; filename=card.json"}
          ],
          body: ~s({"message":{"generalPurposeCard":{"content":{"title":"Ready"}}}})
        },
        %Part{
          headers: [
            {"Content-Type", "application/vnd.gsma.botsuggestion.v1.0+json"},
            {"Content-Disposition", "inline; filename=chips.json"}
          ],
          body: ~s({"suggestions":[{"reply":{"displayText":"Thanks"}}]})
        }
      ]
    }

    assert {:ok, encoded} = Multipart.encode(multipart)
    assert {:ok, content_type} = MediaType.encode(Multipart.content_type(multipart))
    assert {:ok, parsed_type} = MediaType.parse(content_type)
    assert {:ok, decoded} = Multipart.decode(parsed_type, IO.iodata_to_binary(encoded))
    assert decoded == multipart
  end

  test "parses quoted media-type boundaries" do
    assert {:ok, media_type} = MediaType.parse(~s(multipart/mixed; boundary="the boundary"))
    assert MediaType.get_parameter(media_type, "boundary") == "the boundary"
    assert {:ok, "multipart/mixed; boundary=\"the boundary\""} = MediaType.encode(media_type)
  end
end
