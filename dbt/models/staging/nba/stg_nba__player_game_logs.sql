with source as (
    select * from {{ source('nba', 'player_game_logs') }}
),
renamed as (
    select
        ---------- ids
        natural_key as player_game_id,
        raw_data:player_id::string as player_id,
        raw_data:team_id::string as team_id,
        raw_data:game_id::string as game_id,
        ---------- strings
        raw_data:player_name::string as player_name,
        raw_data:team_abbreviation::string as team_abbreviation,
        raw_data:team_name::string as team_name,
        -- e.g. "LAL vs. GSW" (home) or "LAL @ GSW" (away); always the team's own side first
        raw_data:matchup::string as matchup,
        split_part(raw_data:matchup::string, ' ', -1) as opponent_team_abbreviation,
        raw_data:season::string as season,
        raw_data:season_type::string as season_type,
        ---------- numerics
        raw_data:min::int as minutes_played,
        raw_data:pts::int as points,
        raw_data:fgm::int as field_goals_made,
        raw_data:fga::int as field_goals_attempted,
        raw_data:fg3m::int as three_pointers_made,
        raw_data:fg3a::int as three_pointers_attempted,
        raw_data:ftm::int as free_throws_made,
        raw_data:fta::int as free_throws_attempted,
        raw_data:oreb::int as offensive_rebounds,
        raw_data:dreb::int as defensive_rebounds,
        raw_data:reb::int as rebounds,
        raw_data:ast::int as assists,
        raw_data:stl::int as steals,
        raw_data:blk::int as blocks,
        raw_data:tov::int as turnovers,
        raw_data:pf::int as personal_fouls,
        raw_data:plus_minus::int as plus_minus,
        raw_data:fantasy_pts::float as fantasy_points,
        ---------- booleans
        contains(raw_data:matchup::string, ' vs. ') as is_home_game,
        case raw_data:wl::string
            when 'W' then true
            when 'L' then false
        end as is_win,
        ---------- dates
        raw_data:game_date::date as game_date,
        ---------- lineage
        extracted_at::timestamp_ntz as extracted_at,
        source_method
    from source
    -- stats.nba.com returns live partial box scores for games in progress
    -- (no W/L yet); keep only completed games so stats are final. The next
    -- extract after the game ends overwrites the raw row via MERGE.
    where raw_data:wl::string is not null
)
select * from renamed
