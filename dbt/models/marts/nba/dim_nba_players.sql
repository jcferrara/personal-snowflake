with

{{
    import_models(
        refs = [ref('stg_nba__players'), ref('stg_nba__teams')],
        ctes = ['players', 'teams']
    )
}},

/* Widen each player with their current team's full name. Players with no
   current team keep a null team. */
players_joined_to_current_teams as (

    select
        ---------- ids
        players.player_id,
        players.current_team_id,
        ---------- strings
        players.player_name,
        players.player_name_last_first,
        players.player_slug,
        players.current_team_abbreviation,
        teams.team_name as current_team_name,
        ---------- numerics
        players.first_season_start_year,
        players.last_season_start_year,
        ---------- booleans
        players.is_on_active_roster,
        players.has_played_games

    from players

    left join teams
        on players.current_team_id = teams.team_id

)

select * from players_joined_to_current_teams
