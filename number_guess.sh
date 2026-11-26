#!/bin/bash
shopt -s extglob
PSQL=(psql -X -q -t -A -U freecodecamp -d number_guess -v ON_ERROR_STOP=1)
echo 'Enter your username:'
IFS= read -r USERNAME || exit 0
USER_INFO=$("${PSQL[@]}" -v username="$USERNAME" <<'SQL'
SELECT user_id || '|' || games_played || '|' || COALESCE(best_game, 0)
FROM users WHERE username = :'username';
SQL
) || exit 1
if [[ -z "$USER_INFO" ]]; then
  USER_ID=$("${PSQL[@]}" -v username="$USERNAME" <<'SQL'
INSERT INTO users(username) VALUES (:'username') RETURNING user_id;
SQL
) || exit 1
  printf 'Welcome, %s! It looks like this is your first time here.\n' "$USERNAME"
else
  IFS='|' read -r USER_ID GAMES BEST <<< "$USER_INFO"
  printf 'Welcome back, %s! You have played %s games, and your best game took %s guesses.\n' "$USERNAME" "$GAMES" "$BEST"
fi
# Rejection sampling avoids bias when mapping Bash RANDOM to 1..1000.
DRAW=$RANDOM
while (( DRAW >= 32000 )); do DRAW=$RANDOM; done
SECRET=$((DRAW % 1000 + 1))
TRIES=0
echo 'Guess the secret number between 1 and 1000:'
while IFS= read -r GUESS; do
  ((TRIES += 1))
  if [[ ! "$GUESS" =~ ^[+-]?[0-9]+$ ]]; then
    echo 'That is not an integer, guess again:'
    continue
  fi
  SIGN=1
  [[ "$GUESS" == -* ]] && SIGN=-1
  DIGITS=${GUESS#[+-]}
  DIGITS=${DIGITS##+(0)}
  DIGITS=${DIGITS:-0}
  # Bound huge inputs before Bash integer arithmetic can overflow.
  if (( ${#DIGITS} > 4 )); then
    NUMBER=$((SIGN * 10001))
  else
    NUMBER=$((SIGN * 10#$DIGITS))
  fi
  if (( NUMBER < SECRET )); then
    echo "It's higher than that, guess again:"
  elif (( NUMBER > SECRET )); then
    echo "It's lower than that, guess again:"
  else
    "${PSQL[@]}" -v id="$USER_ID" -v tries="$TRIES" <<'SQL'
UPDATE users SET games_played = games_played + 1,
  best_game = CASE WHEN best_game IS NULL OR best_game > :tries THEN :tries ELSE best_game END
WHERE user_id = :id;
SQL
    [[ $? -eq 0 ]] || exit 1
    printf 'You guessed it in %s tries. The secret number was %s. Nice job!\n' "$TRIES" "$SECRET"
    exit 0
  fi
done
