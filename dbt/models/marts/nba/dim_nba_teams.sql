with

{{
    import_models(
        refs = [ref('stg_nba__teams'), ref('nba_team_divisions')],
        ctes = ['teams', 'team_divisions']
    )
}},

/* Add each franchise's conference and division from the static seed, which
   stats.nba.com's team list doesn't carry. */
teams_joined_to_divisions as (

    select
        ---------- ids
        teams.team_id,
        ---------- strings
        teams.team_name,
        teams.team_abbreviation,
        teams.team_nickname,
        teams.team_city,
        teams.team_state,
        team_divisions.conference,
        team_divisions.division,
        ---------- numerics
        teams.founded_year

    from teams

    left join team_divisions
        on teams.team_id = team_divisions.team_id

)

select * from teams_joined_to_divisions
