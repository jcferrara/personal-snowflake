{{ config(materialized = 'view') }}

with

{{
    import_models(
        refs = [ref('stg_nba__team_game_logs')],
        ctes = ['team_games']
    )
}},

/* Pair each team's game row with the other team's row for the same game, so
   every row carries its opponent's id and final score. A left join keeps the
   team-game grain even if the opponent's row hasn't landed yet. */
team_games_joined_to_opponents as (

    select
        ---------- ids
        team_games.team_game_id,
        team_games.team_id,
        team_games.game_id,
        opponent_team_games.team_id as opponent_team_id,
        ---------- numerics
        team_games.points as team_points,
        opponent_team_games.points as opponent_points

    from team_games

    left join team_games as opponent_team_games
        on team_games.game_id = opponent_team_games.game_id
        and team_games.team_id != opponent_team_games.team_id

)

select * from team_games_joined_to_opponents
