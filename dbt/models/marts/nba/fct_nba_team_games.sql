with

{{
    import_models(
        refs = [
            ref('stg_nba__team_game_logs'),
            ref('int_nba_team_games_joined_to_opponents')
        ],
        ctes = ['team_games', 'team_game_opponents']
    )
}},

/* Add the opponent's id and score to each team box score, and flag
   overtime games from the team's total player-minutes. */
team_games_joined_to_opponents as (

    select
        ---------- ids
        team_games.team_game_id,
        team_games.team_id,
        team_games.game_id,
        team_game_opponents.opponent_team_id,
        ---------- strings
        team_games.team_abbreviation,
        team_games.opponent_team_abbreviation,
        team_games.matchup,
        team_games.season,
        team_games.season_type,
        ---------- numerics
        team_games.points,
        team_game_opponents.opponent_points,
        team_games.minutes_played,
        team_games.field_goals_made,
        team_games.field_goals_attempted,
        team_games.three_pointers_made,
        team_games.three_pointers_attempted,
        team_games.free_throws_made,
        team_games.free_throws_attempted,
        team_games.offensive_rebounds,
        team_games.defensive_rebounds,
        team_games.rebounds,
        team_games.assists,
        team_games.steals,
        team_games.blocks,
        team_games.turnovers,
        team_games.personal_fouls,
        team_games.plus_minus,
        ---------- booleans
        team_games.is_home_game,
        team_games.is_win,
        -- regulation is 240 player-minutes (5 players x 48); anything more means overtime
        team_games.minutes_played > 240 as is_overtime,
        ---------- dates
        team_games.game_date

    from team_games

    left join team_game_opponents
        on team_games.team_game_id = team_game_opponents.team_game_id

)

select * from team_games_joined_to_opponents
