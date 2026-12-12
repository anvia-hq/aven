export const CODING_MAX_TURNS = 200;

export const HAND_OFF_TURN = 100;

export const WRAP_UP_TURN = 180;

export const HAND_OFF_NOTICE = `[notice] This is an automatic notice from Aven, not from the person: you have used ${HAND_OFF_TURN} of your ${CODING_MAX_TURNS} turns. If the task is still complex or has a lot of work left, stop doing it yourself and call define_goal now: write the objective so a stranger could carry on (what was asked, what is done, what is left), with observable acceptance criteria and verify commands. A run that reaches ${CODING_MAX_TURNS} turns is cut off in the middle of its work. If you are close to done, finish and ignore this.`;

export const WRAP_UP_NOTICE = `[notice] This is an automatic notice from Aven, not from the person: you have used ${WRAP_UP_TURN} of your ${CODING_MAX_TURNS} turns and will be cut off at ${CODING_MAX_TURNS}. Stop starting new work: either finish and verify what is left in the remaining turns, call define_goal to hand off, or report clearly what is done and what remains.`;
