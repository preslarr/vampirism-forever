extends Node

enum MatchState {
	MAIN_MENU = 0,
	LOBBY = 1,
	LOADING = 2,
	HEADSTART = 3,
	HUNT = 4,
	MATCH_OVER = 5,
}

var match_state: MatchState = MatchState.MAIN_MENU
