defmodule ExCpim.Multipart.Part do
  @moduledoc "One MIME part in a CPIM multipart body."

  alias ExCpim.MimeHeaders

  @type t :: %__MODULE__{headers: [MimeHeaders.header()], body: binary()}

  defstruct headers: [], body: <<>>
end

defmodule ExCpim.Multipart do
  @moduledoc """
  Minimal `multipart/*` encoder and decoder for CPIM content bodies.

  The caller obtains the boundary from the enclosing CPIM `Content-Type` header.
  Nested multipart entities and transfer encodings are intentionally left to a
  higher-level MIME implementation if they become necessary.
  """

  alias ExCpim.MimeHeaders
  alias ExCpim.MediaType
  alias ExCpim.Multipart.Part

  @type t :: %__MODULE__{subtype: binary(), boundary: binary(), parts: [Part.t()]}

  defstruct subtype: "mixed", boundary: nil, parts: []

  @spec from_media_type(MediaType.t()) :: {:ok, t()} | {:error, term()}
  def from_media_type(%MediaType{type: "multipart", subtype: subtype} = media_type) do
    case MediaType.get_parameter(media_type, "boundary") do
      nil ->
        {:error, :missing_multipart_boundary}

      <<>> ->
        {:error, :missing_multipart_boundary}

      boundary ->
        with :ok <- check_boundary(boundary),
             do: {:ok, %__MODULE__{subtype: subtype, boundary: boundary}}
    end
  end

  def from_media_type(%MediaType{}), do: {:error, :not_multipart}

  @spec content_type(t()) :: MediaType.t()
  def content_type(%__MODULE__{subtype: subtype, boundary: boundary}) do
    %MediaType{type: "multipart", subtype: subtype, parameters: [{"boundary", boundary}]}
  end

  @spec decode(MediaType.t(), binary()) :: {:ok, t()} | {:error, term()}
  def decode(%MediaType{} = media_type, body) when is_binary(body) do
    with {:ok, multipart} <- from_media_type(media_type),
         {:ok, parts} <- decode_parts(body, multipart.boundary) do
      {:ok, %{multipart | parts: parts}}
    end
  end

  @spec encode(t()) :: {:ok, iodata()} | {:error, term()}
  def encode(%__MODULE__{boundary: boundary, parts: parts})
      when is_binary(boundary) and is_list(parts) do
    with :ok <- check_boundary(boundary),
         {:ok, [_ | _] = encoded_parts} <- encode_parts(parts, boundary, []) do
      {:ok, [Enum.reverse(encoded_parts), "--", boundary, "--\r\n"]}
    else
      {:ok, []} -> {:error, :empty_multipart}
      {:error, _} = error -> error
    end
  end

  def encode(%__MODULE__{}), do: {:error, :invalid_multipart}

  defp check_boundary(boundary) do
    if is_binary(boundary) and Regex.match?(~r/\A[0-9a-zA-Z'()+_,.\/:=? -]{1,70}\z/, boundary) and
         not String.ends_with?(boundary, " ") do
      :ok
    else
      {:error, :invalid_multipart_boundary}
    end
  end

  # Match whole delimiter lines against bytes (not Unicode). The CRLF
  # before a delimiter belongs to the delimiter, not to the preceding part.
  defp decode_parts(body, boundary) do
    marker =
      Regex.compile!("(?:\\A|\\r\\n)--" <> Regex.escape(boundary) <> "(--)?[ \\t]*(?:\\r\\n|\\z)")

    read_parts(body, marker, :preamble)
  end

  defp read_parts(blob, marker, acc) do
    case Regex.run(marker, blob, return: :index) do
      nil when acc == :preamble ->
        {:error, :invalid_multipart_opening_boundary}

      nil ->
        {:error, :missing_multipart_closing_boundary}

      [_, _] when acc == :preamble ->
        {:error, :empty_multipart}

      [{at, length} | closing] ->
        rest = binary_part(blob, at + length, byte_size(blob) - at - length)

        if acc == :preamble do
          read_parts(rest, marker, [])
        else
          with {:ok, part} <- decode_part(binary_part(blob, 0, at)) do
            case closing do
              [] -> read_parts(rest, marker, [part | acc])
              [_] -> {:ok, Enum.reverse([part | acc])}
            end
          end
        end
    end
  end

  defp decode_part("\r\n" <> body), do: {:ok, %Part{body: body}}

  defp decode_part(blob) do
    case :binary.match(blob, "\r\n\r\n") do
      :nomatch ->
        {:error, :invalid_multipart_part}

      {index, 4} ->
        header_blob = binary_part(blob, 0, index)
        body_start = index + 4
        body = binary_part(blob, body_start, byte_size(blob) - body_start)

        with {:ok, headers} <- MimeHeaders.decode(header_blob) do
          {:ok, %Part{headers: headers, body: body}}
        end
    end
  end

  defp check_collision(body, boundary) do
    if String.starts_with?(body, "--" <> boundary) or
         :binary.match(body, "\r\n--" <> boundary) != :nomatch,
       do: {:error, :multipart_boundary_collision},
       else: :ok
  end

  defp encode_parts([], _boundary, acc), do: {:ok, acc}

  defp encode_parts([%Part{headers: headers, body: body} | rest], boundary, acc)
       when is_binary(body) do
    with {:ok, encoded_headers} <- MimeHeaders.encode(headers),
         :ok <- check_collision(body, boundary) do
      encoded_part = ["--", boundary, "\r\n", encoded_headers, "\r\n", body, "\r\n"]
      encode_parts(rest, boundary, [encoded_part | acc])
    end
  end

  defp encode_parts([_part | _rest], _boundary, _acc), do: {:error, :invalid_multipart_part}
end
