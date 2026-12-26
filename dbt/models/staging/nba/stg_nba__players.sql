with source as (
    select * from {{ source('nba', 'players') }}
),
renamed as (
    select
        ---------- ids
        natural_key as player_id,
        -- stats.nba.com uses team_id 0 for players not on a current roster
        nullif(raw_data:team_id::int, 0)::string as current_team_id,
        ---------- strings
        raw_data:display_first_last::string as player_name,
        raw_data:display_last_comma_first::string as player_name_last_first,
        raw_data:player_slug::string as player_slug,
        nullif(raw_data:team_abbreviation::string, '') as current_team_abbreviation,
        ---------- numerics
        raw_data:from_year::int as first_season_start_year,
        raw_data:to_year::int as last_season_start_year,
        ---------- booleans
        raw_data:rosterstatus::int = 1 as is_on_active_roster,
        raw_data:games_played_flag::string = 'Y' as has_played_games,
        ---------- lineage
        extracted_at::timestamp_ntz as extracted_at,
        source_method
    from source
)
select * from renamed
