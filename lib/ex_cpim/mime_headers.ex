defmodule ExCpim.MimeHeaders do
  @moduledoc false

  @type header :: {binary(), binary()}

  @spec decode(binary()) :: {:ok, [header()]} | {:error, term()}
  def decode(<<>>), do: {:ok, []}

  def decode(blob) when is_binary(blob) do
    blob
    |> :binary.split("\r\n", [:global])
    |> decode_lines([])
  end

  @spec encode([header()]) :: {:ok, iodata()} | {:error, term()}
  def encode(headers) when is_list(headers) do
    Enum.reduce_while(headers, {:ok, []}, fn header, {:ok, acc} ->
      case encode_header(header) do
        {:ok, encoded} -> {:cont, {:ok, [encoded | acc]}}
        {:error, _reason} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, encoded} -> {:ok, Enum.reverse(encoded)}
      {:error, _reason} = error -> error
    end
  end

  @spec get([header()], binary()) :: binary() | nil
  def get(headers, name) when is_list(headers) and is_binary(name) do
    wanted = String.downcase(name)

    Enum.find_value(headers, fn {header_name, value} ->
      if String.downcase(header_name) == wanted, do: value
    end)
  end

  @spec all([header()], binary()) :: [binary()]
  def all(headers, name) when is_list(headers) and is_binary(name) do
    wanted = String.downcase(name)

    for {header_name, value} <- headers,
        String.downcase(header_name) == wanted,
        do: value
  end

  @spec put([header()], binary(), binary()) :: [header()]
  def put(headers, name, value) when is_list(headers) and is_binary(name) and is_binary(value) do
    wanted = String.downcase(name)

    case Enum.find_index(headers, fn {header_name, _value} ->
           String.downcase(header_name) == wanted
         end) do
      nil -> headers ++ [{name, value}]
      index -> List.replace_at(headers, index, {name, value})
    end
  end

  defp decode_lines([], acc), do: {:ok, Enum.reverse(acc)}

  defp decode_lines([line | rest], [{name, value} | acc]) do
    cond do
      not valid_text?(line) -> {:error, {:invalid_header, line}}
      continuation?(line) -> decode_lines(rest, [{name, value <> line} | acc])
      true -> decode_new_header(line, rest, [{name, value} | acc])
    end
  end

  defp decode_lines([line | rest], []) do
    decode_new_header(line, rest, [])
  end

  defp decode_new_header(line, rest, acc) do
    case :binary.match(line, ":") do
      {0, _length} ->
        {:error, {:invalid_header, line}}

      :nomatch ->
        {:error, {:invalid_header, line}}

      {index, 1} ->
        name = binary_part(line, 0, index)
        value = binary_part(line, index + 1, byte_size(line) - index - 1)

        if valid_name?(name) and valid_text?(value) do
          decode_lines(rest, [{name, Regex.replace(~r/\A[ \t]+/, value, "")} | acc])
        else
          {:error, {:invalid_header, line}}
        end
    end
  end

  defp encode_header({name, value}) when is_binary(name) and is_binary(value) do
    if valid_name?(name) and valid_text?(value) do
      {:ok, [name, ": ", value, "\r\n"]}
    else
      {:error, {:invalid_header, {name, value}}}
    end
  end

  defp encode_header(header), do: {:error, {:invalid_header, header}}

  defp continuation?(<<first, _rest::binary>>) when first in [?\s, ?\t], do: true
  defp continuation?(_line), do: false

  defp valid_name?(name), do: Regex.match?(~r/\A[\x21-\x39\x3B-\x7E]+\z/, name)

  defp valid_text?(value) do
    not Regex.match?(~r/[\x00-\x08\x0A-\x1F\x7F]/, value)
  end
end
