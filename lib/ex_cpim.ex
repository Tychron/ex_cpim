defmodule ExCpim do
  @moduledoc """
  CPIM encoding and decoding.

  The module delegates message work to `ExCpim.Message` so consumers can use a
  compact API without giving up the explicit message struct.
  """

  alias ExCpim.Message

  @spec decode(binary()) :: {:ok, Message.t()} | {:error, term()}
  defdelegate decode(blob), to: Message

  @spec encode(Message.t()) :: {:ok, iodata()} | {:error, term()}
  defdelegate encode(message), to: Message
end
