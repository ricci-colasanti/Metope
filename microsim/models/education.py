"""Education model stub - placeholder for future implementation."""

import pandas as pd
from core.base_model import DemographicModel


class EducationModel(DemographicModel):
    """Education model - TO BE IMPLEMENTED."""
    
    def __init__(self, config):
        super().__init__(config)
        self.required_columns = ['age', 'education_level']
        self.generated_columns = ['education_level', 'graduation_year']
    
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        # TODO: Implement education transitions
        # This is a placeholder that does nothing
        return population
    
    def get_parameters(self) -> dict:
        return {
            'type': 'education',
            'status': 'not_implemented'
        }
