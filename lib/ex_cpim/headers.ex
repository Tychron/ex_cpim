defmodule ExCpim.Headers do
  @moduledoc """
  Ordered, case-sensitive CPIM metadata (RFC 3862 §§2.2 and 3.6).

  Ordinary fields are pairs. Parameterised fields use {name, parameters, value}.
  Values and parameter tokens retain their wire spelling, including quotes and
  escape sequences. The MIME content headers use ExCpim.MimeHeaders instead.
  """

  @type parameter :: {binary(), binary()}
  @type header :: {binary(), binary()} | {binary(), [parameter()], binary()}

  @name ~r/\A[A-Za-z0-9!#$%&'*+^_\x60|~-]+\z/
  @parameter ~r/\A;([^=; ]+)=("(?:[^"\\]|\\.)*"|[^;" ]+)(?=;| )/
  @token ~r/\A[.A-Za-z0-9!#$%&'*+^_\x60|~\x80-\xFF-]+\z/
  @quoted ~r/\A"(?:[^"\\]|\\(?:[btnr"'\\]|u[0-9a-fA-F]{4}))*"\z/

  @spec decode(binary()) :: {:ok, [header()]} | {:error, term()}
  def decode(""), do: {:ok, []}

  def decode(blob) when is_binary(blob) do
    lines = :binary.split(blob, "\r\n", [:global])
    map_fields(lines, &decode_line/1)
  end

  @spec encode([header()]) :: {:ok, iodata()} | {:error, term()}
  def encode(headers) when is_list(headers), do: map_fields(headers, &encode_field/1)

  @spec get([header()], binary()) :: binary() | nil
  def get(headers, name) do
    case List.keyfind(headers, name, 0) do
      nil -> nil
      field -> value(field)
    end
  end

  @spec all([header()], binary()) :: [binary()]
  def all(headers, name), do: for(field <- headers, elem(field, 0) == name, do: value(field))

  @spec put([header()], binary(), binary()) :: [header()]
  def put(headers, name, value) do
    case List.keyfind(headers, name, 0) do
      {^name, params, _} -> List.keyreplace(headers, name, 0, {name, params, value})
      _ -> List.keystore(headers, name, 0, {name, value})
    end
  end

  defp value({_, v}), do: v
  defp value({_, _, v}), do: v

  defp map_fields(fields, fun) do
    Enum.reduce_while(fields, {:ok, []}, fn field, {:ok, acc} ->
      case fun.(field) do
        :error -> {:halt, {:error, {:invalid_header, field}}}
        result -> {:cont, {:ok, [result | acc]}}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp decode_line(line) do
    with [name, rest] <- :binary.split(line, ":"),
         true <- valid_name?(name),
         {:ok, params, value} <- parameters(rest, []),
         true <- valid_value?(value) do
      if params == [], do: {name, value}, else: {name, params, value}
    else
      _ -> :error
    end
  end

  defp parameters(" " <> value, acc), do: {:ok, Enum.reverse(acc), value}

  defp parameters(";" <> _ = rest, acc) do
    with [raw, name, token] <- Regex.run(@parameter, rest),
         true <- valid_param?({name, token}) do
      size = byte_size(raw)
      parameters(binary_part(rest, size, byte_size(rest) - size), [{name, token} | acc])
    else
      _ -> :error
    end
  end

  defp parameters(_, _), do: :error

  defp encode_field({name, value}), do: encode_field({name, [], value})

  defp encode_field({name, params, value}) when is_list(params) do
    if valid_name?(name) and valid_value?(value) and Enum.all?(params, &valid_param?/1) do
      [name, ":", for({key, token} <- params, do: [";", key, "=", token]), " ", value, "\r\n"]
    else
      :error
    end
  end

  defp encode_field(_), do: :error

  defp valid_name?(name) when is_binary(name) do
    case :binary.split(name, ".") do
      [local] -> Regex.match?(@name, local)
      [prefix, local] -> Regex.match?(@name, prefix) and Regex.match?(@name, local)
    end
  end

  defp valid_name?(_), do: false

  # RFC 3862 §3.3 uses the tag grammar of RFC 3066 §2.1.
  defp valid_param?({"lang", token}) when is_binary(token) do
    Regex.match?(~r/\A[A-Za-z]{1,8}(?:-[A-Za-z0-9]{1,8})*\z/, token)
  end

  defp valid_param?({name, token}) when is_binary(name) and is_binary(token) do
    Regex.match?(@name, name) and valid_text?(token) and
      (Regex.match?(@token, token) or Regex.match?(@quoted, token))
  end

  defp valid_param?(_), do: false

  defp valid_value?(value) do
    is_binary(value) and valid_text?(value) and not String.starts_with?(value, " ") and
      not String.ends_with?(value, " ")
  end

  defp valid_text?(text), do: String.valid?(text) and not Regex.match?(~r/[\x00-\x1F\x7F]/, text)
end
