"""Simple age increment model."""

import pandas as pd
from core.base_model import DemographicModel


class AgeModel(DemographicModel):
    """Simply increments everyone's age by 1 each year."""
    
    def __init__(self, config):
        super().__init__(config)
        self.required_columns = ['age']
        self.generated_columns = ['age']
    
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        population['age'] = population['age'] + 1
        return population
    
    def get_parameters(self) -> dict:
        return {'type': 'age_increment', 'increment': 1}
