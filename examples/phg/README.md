# Polynomial games

Run these through the [PHG checker](../../PHG.md). Start with `jump.json`.
It reaches a goal at time one and sets x to 4/3. The two answers are true and false.

The other four games claim that a number of consecutive moves takes a minimum time.
Their descriptions explain why, and the checker verifies the claim before it answers.

| File | Moves | Minimum time | Features |
| --- | ---: | ---: | --- |
| clock_game.json | 2 | 1 | Zero-time first loop, reset to zero |
| two_rooms.json | 2 | 3/2 | Interval rates in both directions |
| water_tank.json | 2 | 1 | Competing agents and a half-open jump |
| alarm_relay.json | 4 | 1 | Zero-delay alarm and acknowledgement |

`jump.json` and `clock_game.json` are decided within two seconds. The claimed minimum
times of all four games are verified in about a second. Most queries of the other three games
exceed 40 seconds at their full time bound, because their winning sets become nonlinear after
a few jumps. Use a smaller time bound or `max_steps` to explore them.
