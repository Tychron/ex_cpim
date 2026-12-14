defmodule ExCpim.Message do
  @moduledoc """
  A CPIM message has two header blocks: CPIM message headers, then MIME content
  headers, followed by the payload bytes.
  """

  alias ExCpim.{Headers, MimeHeaders}

  @type header :: Headers.header()

  @type t :: %__MODULE__{
          headers: [header()],
          content_headers: [MimeHeaders.header()],
          body: binary(),
          raw_content_headers: binary() | nil
        }

  defstruct headers: [], content_headers: [], body: <<>>, raw_content_headers: nil

  @spec decode(binary()) :: {:ok, t()} | {:error, term()}
  def decode(blob) when is_binary(blob) do
    with {:ok, message_header_block, content} <- take_header_block(blob),
         {:ok, content_header_block, body} <- take_header_block(content),
         {:ok, headers} <- Headers.decode(message_header_block),
         {:ok, content_headers} <- MimeHeaders.decode(content_header_block),
         :ok <- check_type(content_headers) do
      {:ok,
       %__MODULE__{
         headers: headers,
         content_headers: content_headers,
         body: body,
         raw_content_headers: original_block(content_headers, content_header_block)
       }}
    end
  end

  @spec encode(t()) :: {:ok, iodata()} | {:error, term()}
  def encode(
        %__MODULE__{headers: headers, content_headers: content_headers, body: body} = message
      )
      when is_binary(body) do
    with {:ok, encoded_headers} <- Headers.encode(headers),
         {:ok, encoded_content_headers} <-
           encode_content_headers(content_headers, message.raw_content_headers),
         :ok <- check_type(content_headers) do
      {:ok, [encoded_headers, "\r\n", encoded_content_headers, "\r\n", body]}
    end
  end

  def encode(%__MODULE__{}), do: {:error, :body_must_be_a_binary}

  @spec get_header(t(), binary()) :: binary() | nil
  def get_header(%__MODULE__{headers: headers}, name), do: Headers.get(headers, name)

  @spec get_content_header(t(), binary()) :: binary() | nil
  def get_content_header(%__MODULE__{content_headers: headers}, name),
    do: MimeHeaders.get(headers, name)

  @spec put_header(t(), binary(), binary()) :: t()
  def put_header(%__MODULE__{headers: headers} = message, name, value) do
    %{message | headers: Headers.put(headers, name, value)}
  end

  @spec put_content_header(t(), binary(), binary()) :: t()
  def put_content_header(%__MODULE__{content_headers: headers} = message, name, value) do
    %{message | content_headers: MimeHeaders.put(headers, name, value), raw_content_headers: nil}
  end

  # RFC 3862 §6. Keep a non-canonical MIME block only if unfolding or
  # field spacing would change its bytes. Never replay stale or unchecked bytes.
  defp original_block(headers, block) do
    {:ok, encoded} = MimeHeaders.encode(headers)
    if IO.iodata_to_binary(encoded) != block <> "\r\n", do: block
  end

  defp encode_content_headers(headers, raw) when is_binary(raw) do
    case MimeHeaders.decode(raw) do
      {:ok, ^headers} -> {:ok, [raw, "\r\n"]}
      _ -> MimeHeaders.encode(headers)
    end
  end

  defp encode_content_headers(headers, _), do: MimeHeaders.encode(headers)

  defp check_type(headers) do
    case MimeHeaders.all(headers, "Content-Type") do
      [value] ->
        case ExCpim.MediaType.parse(value) do
          {:ok, _} -> :ok
          _ -> {:error, :invalid_content_type}
        end

      [] ->
        {:error, :missing_content_type}

      _ ->
        {:error, :invalid_content_type}
    end
  end

  defp take_header_block("\r\n" <> rest), do: {:ok, "", rest}

  defp take_header_block(blob) do
    case :binary.match(blob, "\r\n\r\n") do
      :nomatch ->
        {:error, :missing_header_terminator}

      {index, 4} ->
        rest_start = index + 4
        rest_size = byte_size(blob) - rest_start

        {:ok, binary_part(blob, 0, index), binary_part(blob, rest_start, rest_size)}
    end
  end
end
