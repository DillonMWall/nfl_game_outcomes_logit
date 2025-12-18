NFL Game Outcome Prediction Model

This repository contains a logistic regression–based model for predicting NFL game outcomes (win/loss) using a small, interpretable set of matchup-based features. The model is designed to emphasize clarity, statistical rigor, and reproducibility rather than maximal complexity.

In testing through the 2025 NFL season, this approach matched or exceeded the accuracy of more complex models (e.g., XGBoost, Random Forest, LightGBM), while remaining more interpretable.

The goal of the project is to predict win probabilities for upcoming NFL games using historical team performance and contextual information, while maintaining interpretability and stability across seasons.

Note: This repository is intended to demonstrate modeling logic and code structure rather than serve as a fully runnable, end-to-end pipeline. Data ingestion and preprocessing occur upstream and are not included here.

# ----- Modeling Approach ----- #
The model frames game outcome prediction as a binary classification problem:
Response variable: won_game (1 = win, 0 = loss)

Model: Logistic regression (glm, binomial family)

Rather than predicting scores or margins directly, the model predicts the probability that a team wins a given game. This approach allows for:
- Probabilistic interpretation
- Straightforward calibration
- Transparent feature effects

# ----- Feature Engineering ----- #
All predictors are constructed as team–opponent differentials, reducing dimensionality and ensuring symmetry between the two teams in a game.

Dozens of features fitting this description were tested for predictive value using out-of-fold accuracy in 5-fold cross validation as the primary evaluation metric.

Feature selection emphasized stability across seasons rather than peak single-season performance.

Final features used by the model:
matchup_win_per
Difference in season win percentage between the team and its opponent.

matchup_spd
Difference in season point differential.

matchup_ovr
Difference in overall team grade (use your preferred grading source. This model used PFF's team grades.).

home
Binary indicator for home-field advantage. In international games, home was set to 0 for both teams.

matchup_stars
Difference in number of injured star players between the team and opponent.
Star players were defined upstream using a composite of All-Pro appearances, recent production, and role importance.
Injury designation per player is 0.0 for healthy, 0.5 for playing through reported injury, or 1.0 for missing from game (for any reason).

Only features that demonstrated stability and interpretability were retained in the final model.


# ----- Handling Missing Data (Week 1 Imputation) ----- #

Certain season-level features (e.g., point differential) are unavailable in Week 1.

To address this:
Week 1 values are imputed using Week 16 data from the previous season.
Week 16 is chosen to avoid distortions from late-season anomalies (e.g., resting starters, clinched playoff positions).
This imputation strategy is applied only when necessary and only to predictors, not outcomes.

# ----- Cross-Validation and Evaluation ----- #
Model validation is performed using K-fold cross-validation on the training data:
K = 5 folds

Out-of-fold predicted probabilities are used to assess:
- Calibration
- Model accuracy by probability bucket
- Overall model stability
- Predictive contribution of individual predictors (via coefficient estimates and p-values)

Cross-validation is used strictly for evaluation and diagnostic purposes.
The final production model is refit on the full training dataset.

# ----- Data Requirements ----- #
The model expects a pre-processed CSV file located at:
data/scores_full_data_<date_id>.csv

date_id format:
YYYYWW

Required columns include (non-exhaustive):
team
opponent
full_game_id
won_game
home
per
opp_per
season_point_differential
ovr
opp_ovr
off_star_out
def_star_out

Note:
Raw data collection, scraping, and upstream preprocessing are performed outside this repository. This project focuses on modeling and feature construction.

# ----- Output ----- #
The script produces:
A CSV file containing predicted win probabilities for upcoming games:
<YYYYWW>_outcome_predictions.csv

A returned tibble with:
home team
home win probability
away team
away win probability

Win probabilities are estimated independently for each team. While matchup-based features often produce complementary probabilities, the model does not explicitly enforce that paired game probabilities sum to 1.

# ----- How to Run ----- #

Example usage:

outcomes <- run_outcome_model(
  current_year = 2025,
  current_week = 14,
  date_id      = 202514
)

Ensure the expected input file is present in the data/ directory before running.

# ----- Notes and Limitations ----- #

This model prioritizes interpretability over maximal predictive power.

No betting logic or wagering strategy is implemented.
That said, over the 2025 season, prediction accuracy tended to increase as predicted win probability difference increased.
The model does not incorporate live odds, spreads, or totals.

Performance may vary by season due to structural changes in the league.

# ----- Future Work ----- #

Anecdotally, when the model failed it often seemed to coincide with the implosion of a favored team. 
Future versions of this model could include an exploration of probabilistic fragility. Instead of 
attempting to quantify metrics related to a team's relative strength or probability of dominance,
the new model would attempt to identify predictors strongly correlated to losing. The change in
framing is more narrative than mathematical, but could potentially reveal some underexplored signal.

This direction is speculative and conceptual rather than validated.

