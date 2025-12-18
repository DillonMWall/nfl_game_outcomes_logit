# NFL Game Outcome Prediction
# 
# view README file for details

library(tidyverse)

run_outcome_model <- function(current_year, current_week, date_id){

  
  # ---------- Import data ----------- #
  # main dataset
  data_file <- paste0("data/scores_full_data_", date_id, ".csv")
  data_full <- read.csv(data_file, header = T)
  
  # ---------- Engineered Features ---------- #
  # Reduce feature space and boost signal by making some metrics a comparison
  # between team and opponent.
  # "full_game_id" is created upstream. Format is Team1Team2DateID
  # Team1 is the team which is alphabetically first.
  
  data_full <- data_full %>%
    group_by(full_game_id) %>%
    mutate(
      # Comparison single stats by category
      
      # Summary Statistics
      # win percentage
      matchup_win_per = per - opp_per,
      
      # PFF Team grade
      # ovr vs ovr
      matchup_ovr = ovr - opp_ovr,
      
      # Matchup season point differential
      matchup_spd = season_point_differential - rev(season_point_differential),
      
      # Injured stars comparison
      stars_out = off_star_out + def_star_out,
      opp_off_stars = rev(off_star_out),
      opp_def_stars = rev(def_star_out),
      matchup_stars = stars_out - opp_off_stars - opp_def_stars,
      
    ) %>%
    ungroup() %>%
    select(
      year,
      week,
      date_id,
      full_game_id,
      team,
      opponent,
      won_game,
      matchup_win_per,
      matchup_spd,
      matchup_ovr,
      home,
      matchup_stars
    )
  
  # ------ Impute Missing Data ------- #
  
  # The only missing data are for certain features in Week 1 (eg season point
  # differential). For week 1, we will impute data from last season.
  # 
  # By week 18, many teams are relegated, clinched, massively injured, etc.
  # This can increase variance of any particular statistic and make it less
  # representative of the team's true performance.
  # 
  # We use week 16 of the previous year to mitigate those risks.
  
  # Cutoff Week 1 of the first year in the dataset (no prior year from which to impute)
  data_full <- data_full %>%
    filter(
      date_id > 202201
    ) 
  
  # Build a lookup of prior-season week 16 values, shifted to match the next year
  wk16 <- data_full %>%
    filter(week == 16) %>%
    mutate(year = year + 1) %>%     # 2022 wk16 -> maps to 2023 wk1
    select(-week) %>%
    rename_with(~ paste0(.x, "_lag"), -c(team, year))  # suffix everything but keys
  
  # Join lagged values back onto the main table
  data_full <- data_full %>%
    left_join(wk16, by = c("team", "year"))
  
  # Identify columns that actually have lagged partners
  exclusions <- c("won_game", "score", "opp_score")
  cols_to_fill <- setdiff(
    intersect(names(data_full), sub("_lag$", "", names(data_full))),
    exclusions
  )
  
  # For week 1 rows, fill NAs in each col from its *_lag twin
  idx <- data_full$week == 1
  for (col in cols_to_fill) {
    lag_col <- paste0(col, "_lag")
    data_full[[col]][idx] <- dplyr::coalesce(data_full[[col]][idx], data_full[[lag_col]][idx])
  }
  
  # Clean up
  data_full <- dplyr::select(data_full, -dplyr::ends_with("_lag"))
  
  
  # --------- Final data cleanup ------------- #
  
  # games_table for prediction output
  # filter down to one row per game
  games_table <- data_full %>%
    filter(
      # only games that haven't been played yet
      is.na(won_game)
    ) %>%
    distinct(
      # each row == one game
      full_game_id
    ) %>%
    select(
      team,
      opponent
    )
  
  # prepare predictors and response variable for modeling
  data <- data_full %>%
    select(
      -date_id,
      -full_game_id,
      -year,
      -week,
      -opponent
    )  %>%
    mutate(
      home = factor(home, levels = c(0, 1)),
      across(where(is.numeric) & !any_of("won_game"), scale),
      won_game = as.numeric(won_game)
      ) 
  
  data <- data %>% mutate(across(where(is.matrix), as.numeric))
  
  names(data) <- c("team", "won_game", "matchup_win_per", "matchup_spd",
                   "matchup_ovr", "home", "matchup_stars")
  
  # Test Split (New data - unplayed games)
  test_full <- data %>%
    filter(
      is.na(won_game)
    )
  test <- test_full %>%
    select(
      -team
    )
  
  train_full <- data %>%
    filter(
      !is.na(won_game)
    )
  train <- train_full %>%
    select(
      -team
    )
  

  # ---------- Logistic Regression --------- #
  recipe <- as.formula(won_game ~ matchup_win_per + matchup_spd + matchup_ovr + 
                         home + matchup_stars)
  
  # Cross Validation training to confirm usefulness of features
  # Can skip this step once final feature set is confirmed
  set.seed(1)
  K <- 5
  fold <- sample(rep(1:5, length.out = nrow(train)))
  oof_probs <- numeric(nrow(train))
  
  for (k in 1:K) {
    logistic_model <- glm(recipe, data = train[fold != k, ], family = binomial())
    oof_probs[fold == k] <- predict(logistic_model, newdata = train[fold == k, ], type = "response")
  }
  
  bucket_readout_cv <- data.frame(
    probs = oof_probs,
    actual = train$won_game
  ) %>%
    mutate(bucket = cut(
      probs, 
      breaks = seq(0,1,0.1), 
      include.lowest = TRUE, 
      right = TRUE)) %>%
    group_by(bucket) %>%
    summarise(
      n        = n(),
      avg_prob = mean(probs),
      pos_rate = mean(actual),
      accuracy = mean((probs >= 0.5) == actual),
      .groups = "drop"
    )
  
  # Retrain model on the entire dataset
  final_logistic_model <- glm(
    recipe,
    data   = train,
    family = binomial()
  )
  
  # Predictions on new data
  logistic_pred_test <- predict(final_logistic_model, newdata = test, type = "response")
  
  preds <- tibble(
    team = test_full$team,
    pred = ifelse(logistic_pred_test >= 0.50, 1, 0),
    prob = logistic_pred_test
  )
  
  # Get probability comparisons
  # All features are comparative, so the two probabilities will add up to 1
  preds_clean <- games_table %>%
    left_join(
      y = preds %>% select(team, prob),
      by = "team"
    ) %>%
    rename("home_prob" = "prob") %>%
    left_join(
      y = preds %>% select(team, prob),
      by = c("opponent" = "team")
    ) %>%
    rename("away_prob" = "prob") %>%
    select(
      team,
      home_prob,
      opponent,
      away_prob
    )

  filename <- paste0(current_year*100 + current_week, "_outcome_predictions.csv")
  write.csv(preds_clean, filename, row.names = F)
  print("Outcome Predictions exported.")
  
  return(preds_clean)
}

outcomes_table <- run_outcome_model(2025, 14, 202514)
