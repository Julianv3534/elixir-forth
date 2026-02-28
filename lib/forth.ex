defmodule Forth do
  @moduledoc """
  A tiny Forth interpreter.

  `eval/1` receives a program string and returns:

    * `{:ok, stack}` with top of stack at the head of the list
    * `{:error, reason}` where reason is one of:
      * `:stack_underflow`
      * `:invalid_word`
      * `:unknown_word`
      * `:division_by_zero`
  """

  @type error_reason :: :stack_underflow | :invalid_word | :unknown_word | :division_by_zero

  @builtin_words MapSet.new([
                   "+",
                   "-",
                   "*",
                   "/",
                   "dup",
                   "drop",
                   "swap",
                   "over"
                 ])

  @spec eval(String.t()) :: {:ok, [integer()]} | {:error, error_reason()}
  def eval(input) when is_binary(input) do
    tokens = tokenize(input)

    with {:ok, {stack, _words}} <- execute(tokens, [], %{}) do
      {:ok, stack}
    end
  end

  defp tokenize(input) do
    input
    |> String.downcase()
    |> String.split(~r/\s+/, trim: true)
  end

  defp execute([], stack, words), do: {:ok, {stack, words}}

  defp execute([":" | rest], stack, words) do
    define_word(rest, stack, words)
  end

  defp execute([token | rest], stack, words) do
    with {:ok, next_stack} <- run_token(token, stack, words) do
      execute(rest, next_stack, words)
    end
  end

  defp run_token(token, stack, words) do
    cond do
      integer_token?(token) ->
        {:ok, [String.to_integer(token) | stack]}

      Map.has_key?(words, token) ->
        run_expanded(words[token], stack, words)

      builtin_word?(token) ->
        apply_builtin(token, stack)

      true ->
        {:error, :unknown_word}
    end
  end

  defp run_expanded(tokens, stack, words) do
    Enum.reduce_while(tokens, {:ok, stack}, fn token, {:ok, acc_stack} ->
      case run_token(token, acc_stack, words) do
        {:ok, next_stack} -> {:cont, {:ok, next_stack}}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp define_word([], _stack, _words), do: {:error, :invalid_word}

  defp define_word([name | body_and_rest], stack, words) do
    cond do
      integer_token?(name) ->
        {:error, :invalid_word}

      true ->
        with {:ok, body, rest} <- take_word_body(body_and_rest, []),
             {:ok, expanded_body} <- expand_definition(body, words) do
          execute(rest, stack, Map.put(words, name, expanded_body))
        end
    end
  end

  defp take_word_body([], _acc), do: {:error, :unknown_word}

  defp take_word_body([";" | rest], acc), do: {:ok, Enum.reverse(acc), rest}

  defp take_word_body([token | rest], acc), do: take_word_body(rest, [token | acc])

  defp expand_definition(tokens, words) do
    Enum.reduce_while(tokens, {:ok, []}, fn token, {:ok, acc} ->
      cond do
        Map.has_key?(words, token) ->
          # Keep order while accumulating in reverse.
          {:cont, {:ok, Enum.reverse(words[token]) ++ acc}}

        integer_token?(token) or builtin_word?(token) ->
          {:cont, {:ok, [token | acc]}}

        true ->
          {:halt, {:error, :unknown_word}}
      end
    end)
    |> case do
      {:ok, expanded} -> {:ok, Enum.reverse(expanded)}
      {:error, _} = error -> error
    end
  end

  defp builtin_word?(token), do: MapSet.member?(@builtin_words, token)

  defp integer_token?(token) do
    case Integer.parse(token) do
      {_number, ""} -> true
      _ -> false
    end
  end

  defp apply_builtin("+", [a, b | rest]), do: {:ok, [b + a | rest]}
  defp apply_builtin("-", [a, b | rest]), do: {:ok, [b - a | rest]}
  defp apply_builtin("*", [a, b | rest]), do: {:ok, [b * a | rest]}

  defp apply_builtin("/", [0, _b | _rest]), do: {:error, :division_by_zero}
  defp apply_builtin("/", [a, b | rest]), do: {:ok, [div(b, a) | rest]}

  defp apply_builtin("dup", [a | rest]), do: {:ok, [a, a | rest]}
  defp apply_builtin("drop", [_a | rest]), do: {:ok, rest}
  defp apply_builtin("swap", [a, b | rest]), do: {:ok, [b, a | rest]}
  defp apply_builtin("over", [a, b | rest]), do: {:ok, [b, a, b | rest]}

  defp apply_builtin(_builtin, _stack), do: {:error, :stack_underflow}
end
