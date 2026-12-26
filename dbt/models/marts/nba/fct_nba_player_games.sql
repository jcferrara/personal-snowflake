with

{{
    import_models(
        refs = [
            ref('stg_nba__player_game_logs'),
            ref('int_nba_team_games_joined_to_opponents')
        ],
        ctes = ['player_games', 'team_game_opponents']
    )
}},

/* Add the game's opponent and final score to each player box-score line,
   matched on the player's team for that game. */
player_games_joined_to_opponents as (

    select
        player_games.*,
        team_game_opponents.opponent_team_id,
        team_game_opponents.team_points,
        team_game_opponents.opponent_points

    from player_games

    left join team_game_opponents
        on player_games.team_id = team_game_opponents.team_id
        and player_games.game_id = team_game_opponents.game_id

),

/* Count the scoring categories (points, rebounds, assists, steals, blocks)
   where the player reached double digits, for double- and triple-double
   flags. */
double_digit_categories_counted as (

    select
        *,
        iff(points >= 10, 1, 0)
            + iff(rebounds >= 10, 1, 0)
            + iff(assists >= 10, 1, 0)
            + iff(steals >= 10, 1, 0)
            + iff(blocks >= 10, 1, 0) as num_double_digit_categories
    from player_games_joined_to_opponents

),

final as (

    select
        ---------- ids
        player_game_id,
        player_id,
        team_id,
        game_id,
        opponent_team_id,
        ---------- strings
        player_name,
        team_abbreviation,
        opponent_team_abbreviation,
        matchup,
        season,
        season_type,
        ---------- numerics
        minutes_played,
        points,
        field_goals_made,
        field_goals_attempted,
        three_pointers_made,
        three_pointers_attempted,
        free_throws_made,
        free_throws_attempted,
        offensive_rebounds,
        defensive_rebounds,
        rebounds,
        assists,
        steals,
        blocks,
        turnovers,
        personal_fouls,
        plus_minus,
        fantasy_points,
        team_points,
        opponent_points,
        num_double_digit_categories,
        ---------- booleans
        is_home_game,
        is_win,
        num_double_digit_categories >= 2 as is_double_double,
        num_double_digit_categories >= 3 as is_triple_double,
        ---------- dates
        game_date

    from double_digit_categories_counted

)

select * from final
