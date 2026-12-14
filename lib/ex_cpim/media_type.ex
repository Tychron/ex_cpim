defmodule ExCpim.MediaType do
  @moduledoc """
  A small MIME media-type parser suitable for CPIM content headers.

  It deliberately models parameters without interpreting a format-specific value.
  """

  @type parameter :: {binary(), binary()}

  @type t :: %__MODULE__{type: binary(), subtype: binary(), parameters: [parameter()]}

  defstruct type: nil, subtype: nil, parameters: []

  @parameter ~r/\A;[ \t]*([^=; \t]+)[ \t]*=[ \t]*("(?:[^"\\]|\\.)*"|[^"; \t]+)[ \t]*(?=;|\z)/

  @spec parse(binary()) :: {:ok, t()} | {:error, term()}
  def parse(value) when is_binary(value) do
    [essence | _] = :binary.split(value, ";")
    suffix = binary_part(value, byte_size(essence), byte_size(value) - byte_size(essence))

    with true <- valid_text?(value),
         {:ok, type, subtype} <- parse_essence(essence),
         {:ok, parameters} <- parse_parameters(suffix, []) do
      {:ok, %__MODULE__{type: type, subtype: subtype, parameters: parameters}}
    else
      false -> {:error, :invalid_media_type}
      {:error, _} = error -> error
    end
  end

  @spec encode(t()) :: {:ok, binary()} | {:error, term()}
  def encode(%__MODULE__{type: type, subtype: subtype, parameters: parameters}) do
    with true <- token?(type) and token?(subtype),
         {:ok, encoded_parameters} <- encode_parameters(parameters, []) do
      media_type =
        [String.downcase(type) <> "/" <> String.downcase(subtype) | encoded_parameters]
        |> Enum.join("; ")

      {:ok, media_type}
    else
      false -> {:error, :invalid_media_type}
      {:error, _reason} = error -> error
    end
  end

  @spec get_parameter(t(), binary()) :: binary() | nil
  def get_parameter(%__MODULE__{parameters: parameters}, name) when is_binary(name) do
    wanted = String.downcase(name)

    Enum.find_value(parameters, fn {parameter_name, value} ->
      if String.downcase(parameter_name) == wanted, do: value
    end)
  end

  defp parse_essence(essence) do
    case String.split(String.trim(essence), "/", parts: 2) do
      [type, subtype] ->
        if token?(type) and token?(subtype) do
          {:ok, String.downcase(type), String.downcase(subtype)}
        else
          {:error, :invalid_media_type}
        end

      _ ->
        {:error, :invalid_media_type}
    end
  end

  defp parse_parameters("", acc), do: {:ok, Enum.reverse(acc)}

  defp parse_parameters(raw, acc) do
    with [field, name, value] <- Regex.run(@parameter, raw),
         true <- token?(name),
         true <- String.starts_with?(value, "\"") or token?(value) do
      rest = binary_part(raw, byte_size(field), byte_size(raw) - byte_size(field))
      parse_parameters(rest, [{String.downcase(name), unquote_value(value)} | acc])
    else
      _ -> {:error, {:invalid_media_type_parameter, raw}}
    end
  end

  defp encode_parameters([], acc), do: {:ok, Enum.reverse(acc)}

  defp encode_parameters([{name, value} | rest], acc) when is_binary(name) and is_binary(value) do
    if token?(name) and valid_text?(value) do
      encoded_value = if token?(value), do: value, else: quote_value(value)
      encode_parameters(rest, [String.downcase(name) <> "=" <> encoded_value | acc])
    else
      {:error, {:invalid_media_type_parameter, {name, value}}}
    end
  end

  defp encode_parameters([parameter | _rest], _acc),
    do: {:error, {:invalid_media_type_parameter, parameter}}

  defp unquote_value(<<"\"", rest::binary>>) do
    inner = binary_part(rest, 0, byte_size(rest) - 1)
    Regex.replace(~r/\\(.)/, inner, "\\1")
  end

  defp unquote_value(value), do: value

  defp quote_value(value) do
    escaped = value |> String.replace("\\", "\\\\") |> String.replace("\"", "\\\"")
    "\"" <> escaped <> "\""
  end

  defp token?(value) when is_binary(value) do
    value != <<>> and String.match?(value, ~r/\A[!#\$%&'*+\-.^_\`|~0-9A-Za-z]+\z/)
  end

  defp token?(_value), do: false

  defp valid_text?(value), do: not Regex.match?(~r/[\x00-\x08\x0A-\x1F\x7F]/, value)
end
