#!/bin/bash
# setup_microsim.sh - Create complete microsimulation project structure
# Usage: ./setup_microsim.sh [project_name]

set -e  # Exit on error

# Configuration
PROJECT_NAME="${1:-microsim}"
PROJECT_DIR="$(pwd)/${PROJECT_NAME}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}========================================${NC}"
echo -e "${BLUE}Creating Microsimulation Project${NC}"
echo -e "${BLUE}========================================${NC}"
echo -e "Project: ${GREEN}${PROJECT_NAME}${NC}"
echo -e "Location: ${GREEN}${PROJECT_DIR}${NC}"
echo ""

# Function to create directory with message
create_dir() {
    mkdir -p "$1"
    echo -e "  ${GREEN}✓${NC} Created directory: $1"
}

# Function to create file with stub content
create_file() {
    local file_path="$1"
    local content="$2"
    
    # Create directory if it doesn't exist
    mkdir -p "$(dirname "$file_path")"
    
    # Write content to file
    echo "$content" > "$file_path"
    echo -e "  ${GREEN}✓${NC} Created file: $file_path"
}

# Function to create Python package init
create_package() {
    local dir_path="$1"
    create_file "${dir_path}/__init__.py" '"""${PROJECT_NAME} package."""'
}

echo -e "${YELLOW}Creating project structure...${NC}"

# 1. Create main directories
create_dir "${PROJECT_DIR}"
create_dir "${PROJECT_DIR}/core"
create_dir "${PROJECT_DIR}/models"
create_dir "${PROJECT_DIR}/data"
create_dir "${PROJECT_DIR}/config"
create_dir "${PROJECT_DIR}/outputs"
create_dir "${PROJECT_DIR}/tests"

echo ""

# 2. Create __init__.py files
echo -e "${YELLOW}Creating package init files...${NC}"
create_package "${PROJECT_DIR}/core"
create_package "${PROJECT_DIR}/models"
create_package "${PROJECT_DIR}/data"
create_package "${PROJECT_DIR}/tests"

echo ""

# 3. Create core module files
echo -e "${YELLOW}Creating core modules...${NC}"

# core/base_model.py
cat > "${PROJECT_DIR}/core/base_model.py" << 'EOF'
"""Base model interface for all demographic models."""

from abc import ABC, abstractmethod
import pandas as pd


class DemographicModel(ABC):
    """Base interface that all models must implement."""
    
    def __init__(self, config: dict):
        self.config = config
        self.name = self.__class__.__name__
        self.required_columns = []
        self.generated_columns = []
    
    @abstractmethod
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        """Apply the model to the population for one year."""
        pass
    
    @abstractmethod
    def get_parameters(self) -> dict:
        """Return model parameters for logging."""
        pass
EOF
echo -e "  ${GREEN}✓${NC} Created core/base_model.py"

# core/data_registry.py
cat > "${PROJECT_DIR}/core/data_registry.py" << 'EOF'
"""Central registry for all external data used by models."""


class DataRegistry:
    """Central store for all external data that models might need."""
    
    def __init__(self):
        self.data = {}
    
    def register(self, key: str, value):
        """Store a dataset."""
        self.data[key] = value
    
    def get(self, key: str):
        """Retrieve a dataset."""
        return self.data.get(key)
    
    def list_keys(self):
        """List all registered data keys."""
        return list(self.data.keys())
EOF
echo -e "  ${GREEN}✓${NC} Created core/data_registry.py"

# core/loader.py
cat > "${PROJECT_DIR}/core/loader.py" << 'EOF'
"""Dynamic model loader for microsimulation."""

import yaml
import importlib
from typing import Dict, Set, List
import logging

logger = logging.getLogger(__name__)


class ModelLoader:
    """Dynamically loads models from configuration with validation."""
    
    def __init__(self, config_path: str):
        self.config_path = config_path
        self.models = []
        self.model_configs = []
        self._config = None
    
    def load_config(self) -> Dict:
        """Load and validate the YAML configuration."""
        if self._config is None:
            with open(self.config_path, 'r') as f:
                self._config = yaml.safe_load(f)
            
            if 'models' not in self._config:
                raise ValueError("Configuration must contain 'models' section")
        
        return self._config
    
    def get_all_required_columns(self) -> Set[str]:
        """Get all columns required by at least one enabled model."""
        config = self.load_config()
        required_cols = set()
        
        for model_cfg in config['models']:
            if model_cfg.get('enabled', True):
                required_cols.update(model_cfg.get('requires_columns', []))
        
        return required_cols
    
    def get_all_optional_columns(self) -> Set[str]:
        """Get all optional columns used by at least one enabled model."""
        config = self.load_config()
        optional_cols = set()
        
        for model_cfg in config['models']:
            if model_cfg.get('enabled', True):
                optional_cols.update(model_cfg.get('optional_columns', []))
        
        return optional_cols
    
    def get_all_generated_columns(self) -> Set[str]:
        """Get all columns that will be generated/updated by models."""
        config = self.load_config()
        generated_cols = set()
        
        for model_cfg in config['models']:
            if model_cfg.get('enabled', True):
                generated_cols.update(model_cfg.get('generates_columns', []))
        
        return generated_cols
    
    def load_models(self, data_registry=None) -> List:
        """Load all enabled models from the config."""
        config = self.load_config()
        
        model_configs = sorted(config['models'], key=lambda x: x.get('priority', 999))
        self.model_configs = model_configs
        
        for model_cfg in model_configs:
            if not model_cfg.get('enabled', True):
                logger.info(f"Skipping disabled model: {model_cfg['name']}")
                continue
            
            try:
                module_path, class_name = model_cfg['module_path'].rsplit('.', 1)
                module = importlib.import_module(module_path)
                model_class = getattr(module, class_name)
                
                if data_registry:
                    model_cfg['config']['data_registry'] = data_registry
                
                model_instance = model_class(model_cfg['config'])
                model_instance.name = model_cfg['name']
                model_instance.requires_columns = model_cfg.get('requires_columns', [])
                model_instance.optional_columns = model_cfg.get('optional_columns', [])
                model_instance.generates_columns = model_cfg.get('generates_columns', [])
                
                self.models.append(model_instance)
                logger.info(f"Loaded model: {model_cfg['name']}")
                
            except Exception as e:
                logger.error(f"Failed to load model {model_cfg['name']}: {e}")
                raise
        
        return self.models
EOF
echo -e "  ${GREEN}✓${NC} Created core/loader.py"

# core/engine.py
cat > "${PROJECT_DIR}/core/engine.py" << 'EOF'
"""Parallel microsimulation engine."""

import pandas as pd
from multiprocessing import Pool, cpu_count
from functools import partial
import logging
from typing import List
from pathlib import Path

logger = logging.getLogger(__name__)


class MicrosimulationEngine:
    """Parallel microsimulation engine that runs models on area chunks."""
    
    def __init__(self, initial_population: pd.DataFrame, models: List, 
                 data_registry=None):
        self.population = initial_population.copy()
        self.models = models
        self.data_registry = data_registry
        self.current_year = 2025
        self.end_year = 2035
        self.num_processes = cpu_count()
        
        # Ensure area column exists for parallelization
        if 'area' not in self.population.columns:
            self.population['area'] = 0
        
    def _process_area(self, area_df: pd.DataFrame, year: int, models: List) -> pd.DataFrame:
        """Process a single area's data through all models (runs in separate process)."""
        area_data = area_df.copy()
        
        for model in models:
            area_data = model.transition(area_data, year)
        
        return area_data
    
    def run_year(self, year: int) -> pd.DataFrame:
        """Run one year of simulation in parallel across areas."""
        area_groups = [group for _, group in self.population.groupby('area')]
        
        if len(area_groups) == 0:
            raise ValueError("No data to process!")
        
        if len(area_groups) == 1:
            logger.info(f"Single area - running sequentially")
            processed = [self._process_area(area_groups[0], year, self.models)]
        else:
            logger.info(f"Processing {len(area_groups)} areas using {self.num_processes} cores")
            process_func = partial(self._process_area, year=year, models=self.models)
            
            with Pool(processes=self.num_processes) as pool:
                processed = pool.map(process_func, area_groups)
        
        return pd.concat(processed, ignore_index=True)
    
    def run(self, end_year: int = None) -> pd.DataFrame:
        """Run the full simulation."""
        if end_year:
            self.end_year = end_year
        
        logger.info(f"Starting simulation from {self.current_year} to {self.end_year}")
        
        for year in range(self.current_year, self.end_year + 1):
            logger.info(f"Simulating year {year}")
            self.population = self.run_year(year)
            
            alive = self.population[self.population['alive']].shape[0] if 'alive' in self.population.columns else len(self.population)
            logger.info(f"Year {year} complete: {alive} alive")
            
            if year % 2 == 0:
                self._save_checkpoint(year)
        
        logger.info("Simulation complete!")
        return self.population
    
    def _save_checkpoint(self, year: int):
        """Save a checkpoint of the population."""
        Path('outputs').mkdir(exist_ok=True)
        filename = f"outputs/population_{year}.csv"
        self.population.to_csv(filename, index=False)
        logger.info(f"Checkpoint saved: {filename}")
EOF
echo -e "  ${GREEN}✓${NC} Created core/engine.py"

# core/data_checker.py (full version)
cat > "${PROJECT_DIR}/core/data_checker.py" << 'EOF'
"""Flexible data validator using YAML specifications."""

import pandas as pd
from typing import Set, List, Dict, Tuple, Optional
import logging
import yaml

logger = logging.getLogger(__name__)


class DataChecker:
    """
    Fully configurable data validator using YAML specifications.
    No hardcoded column checks!
    """
    
    def __init__(self, config_path: str):
        self.config_path = config_path
        self.data_specs = None
        self.required_cols = set()
        self.optional_cols = set()
        self.generated_cols = set()
        self._load_specs()
    
    def _load_specs(self):
        """Load data specifications from YAML."""
        with open(self.config_path, 'r') as f:
            config = yaml.safe_load(f)
        
        self.data_specs = config.get('data_specs', {})
        if not self.data_specs:
            logger.warning("No data specifications found in YAML. Using minimal validation.")
    
    def _get_column_spec(self, column_name: str) -> Optional[Dict]:
        """Get the specification for a column from YAML."""
        if not self.data_specs:
            return None
        
        required = self.data_specs.get('required_columns', {})
        if column_name in required:
            return required[column_name]
        
        optional = self.data_specs.get('optional_columns', {})
        if column_name in optional:
            return optional[column_name]
        
        return None
    
    def check_population(self, population: pd.DataFrame, 
                         strict_mode: bool = True,
                         model_loader: Optional['ModelLoader'] = None) -> Tuple[bool, List[str]]:
        """Validate population DataFrame against YAML specifications and model requirements."""
        errors = []
        warnings = []
        
        # 1. Get model requirements if model_loader provided
        if model_loader:
            self.required_cols = model_loader.get_all_required_columns()
            self.optional_cols = model_loader.get_all_optional_columns()
            self.generated_cols = model_loader.get_all_generated_columns()
            
            missing_required = self.required_cols - set(population.columns)
            if missing_required:
                errors.append(f"MISSING REQUIRED COLUMNS (from models): {', '.join(missing_required)}")
            
            missing_optional = self.optional_cols - set(population.columns)
            if missing_optional:
                warnings.append(f"Missing optional columns (from models): {', '.join(missing_optional)}")
        
        # 2. Validate against YAML specifications for ALL columns
        for col in population.columns:
            spec = self._get_column_spec(col)
            if spec:
                col_errors, col_warnings = self._validate_column(population[col], col, spec)
                errors.extend(col_errors)
                warnings.extend(col_warnings)
        
        # 3. Check for required columns that might not be in YAML specs
        if model_loader:
            if self.data_specs and 'required_columns' in self.data_specs:
                yaml_required = set(self.data_specs['required_columns'].keys())
                model_only_required = self.required_cols - yaml_required
                if model_only_required:
                    warnings.append(f"Columns required by models but not in YAML specs: {', '.join(model_only_required)}")
        
        # 4. Check for unexpected columns
        if self.data_specs:
            all_known_cols = set(self.data_specs.get('required_columns', {}).keys())
            all_known_cols.update(self.data_specs.get('optional_columns', {}).keys())
            if model_loader:
                all_known_cols.update(self.required_cols)
                all_known_cols.update(self.optional_cols)
            
            unexpected = set(population.columns) - all_known_cols - self.generated_cols
            if unexpected:
                warnings.append(f"Unexpected columns (not in YAML or model requirements): {', '.join(unexpected)}")
        
        for warning in warnings:
            logger.warning(warning)
        
        for error in errors:
            logger.error(error)
        
        if strict_mode:
            is_valid = len(errors) == 0
        else:
            critical_patterns = ["MISSING REQUIRED", "null values", "invalid value", "type mismatch"]
            critical_errors = [e for e in errors if any(pattern in e for pattern in critical_patterns)]
            is_valid = len(critical_errors) == 0
        
        return is_valid, errors + warnings
    
    def _validate_column(self, series: pd.Series, col_name: str, 
                         spec: Dict) -> Tuple[List[str], List[str]]:
        """Validate a single column against its specification."""
        errors = []
        warnings = []
        
        # 1. Check data type
        if 'dtype' in spec:
            actual_dtype = str(series.dtype).lower()
            expected_dtypes = [d.lower() for d in spec['dtype']]
            
            dtype_match = False
            for expected in expected_dtypes:
                if expected in actual_dtype or actual_dtype in expected:
                    dtype_match = True
                    break
            
            if not dtype_match:
                if expected_dtypes and expected_dtypes[0] in ['object', 'string', 'category']:
                    if series.dtype in ['object', 'string', 'category']:
                        dtype_match = True
                elif expected_dtypes and 'int' in expected_dtypes[0]:
                    if pd.api.types.is_numeric_dtype(series):
                        dtype_match = True
            
            if not dtype_match:
                errors.append(f"Column '{col_name}' has type '{actual_dtype}', expected one of {spec['dtype']}")
        
        # 2. Check null values
        if spec.get('nullable', True) == False:
            null_count = series.isnull().sum()
            if null_count > 0:
                errors.append(f"Column '{col_name}' has {null_count} null values but should not be nullable")
        elif spec.get('nullable', True) == True:
            null_count = series.isnull().sum()
            if null_count > 0:
                warnings.append(f"Column '{col_name}' has {null_count} null values (allowed)")
        
        # 3. Check uniqueness
        if spec.get('unique', False):
            duplicates = series.duplicated().sum()
            if duplicates > 0:
                errors.append(f"Column '{col_name}' has {duplicates} duplicate values but should be unique")
        
        # 4. Check allowed values
        if 'allowed_values' in spec:
            allowed = spec['allowed_values']
            invalid_mask = ~series.isin(allowed)
            if series.isnull().any():
                if not spec.get('nullable', True):
                    invalid_mask = invalid_mask & ~series.isnull()
                else:
                    invalid_mask = invalid_mask & ~series.isnull()
            
            invalid_count = invalid_mask.sum()
            if invalid_count > 0:
                invalid_values = series[invalid_mask].head(5).tolist()
                errors.append(f"Column '{col_name}' has {invalid_count} invalid values. Examples: {invalid_values}. Allowed: {allowed}")
        
        # 5. Check numeric range
        if 'range' in spec and len(spec['range']) == 2:
            min_val, max_val = spec['range']
            if pd.api.types.is_numeric_dtype(series):
                if min_val is not None:
                    below_min = series[series < min_val].count()
                    if below_min > 0:
                        errors.append(f"Column '{col_name}' has {below_min} values below minimum {min_val}")
                if max_val is not None:
                    above_max = series[series > max_val].count()
                    if above_max > 0:
                        errors.append(f"Column '{col_name}' has {above_max} values above maximum {max_val}")
        
        return errors, warnings
    
    def generate_data_report(self, population: pd.DataFrame, 
                             model_loader: Optional['ModelLoader'] = None) -> Dict:
        """Generate comprehensive data quality report."""
        report = {
            'total_rows': len(population),
            'total_columns': len(population.columns),
            'columns': {},
            'required_columns': list(self.required_cols) if model_loader else [],
            'optional_columns': list(self.optional_cols) if model_loader else [],
            'generated_columns': list(self.generated_cols) if model_loader else [],
            'data_specs_used': bool(self.data_specs),
            'validation_summary': {
                'passed': 0,
                'failed': 0,
                'warnings': 0
            }
        }
        
        for col in population.columns:
            col_report = {
                'dtype': str(population[col].dtype),
                'null_count': int(population[col].isnull().sum()),
                'null_percentage': float(population[col].isnull().sum() / len(population) * 100),
                'unique_count': int(population[col].nunique()),
                'sample_values': population[col].dropna().head(5).tolist()
            }
            
            spec = self._get_column_spec(col)
            if spec:
                col_report['specification'] = spec
                col_errors, col_warnings = self._validate_column(population[col], col, spec)
                col_report['validation_errors'] = col_errors
                col_report['validation_warnings'] = col_warnings
                col_report['passes_validation'] = len(col_errors) == 0
                
                if len(col_errors) == 0:
                    report['validation_summary']['passed'] += 1
                else:
                    report['validation_summary']['failed'] += 1
                
                if col_warnings:
                    report['validation_summary']['warnings'] += len(col_warnings)
            
            if model_loader:
                if col in self.required_cols:
                    col_report['status'] = '⭐ REQUIRED'
                elif col in self.optional_cols:
                    col_report['status'] = '📋 optional'
                elif col in self.generated_cols:
                    col_report['status'] = '🔧 generated'
                else:
                    col_report['status'] = 'ℹ️ extra'
            
            report['columns'][col] = col_report
        
        numeric_cols = population.select_dtypes(include=['int64', 'float64']).columns
        report['numeric_summary'] = {}
        for col in numeric_cols:
            report['numeric_summary'][col] = {
                'min': float(population[col].min()) if not population[col].isnull().all() else None,
                'max': float(population[col].max()) if not population[col].isnull().all() else None,
                'mean': float(population[col].mean()) if not population[col].isnull().all() else None,
                'std': float(population[col].std()) if not population[col].isnull().all() else None,
                'null_count': int(population[col].isnull().sum())
            }
        
        return report
    
    def print_report(self, report: Dict):
        """Pretty print the data quality report."""
        print("\n" + "="*70)
        print("DATA QUALITY REPORT")
        print("="*70)
        
        print(f"\nPopulation Size: {report['total_rows']:,} individuals")
        print(f"Number of Columns: {report['total_columns']}")
        
        if report.get('data_specs_used'):
            print(f"Validation: {report['validation_summary']['passed']} columns passed, "
                  f"{report['validation_summary']['failed']} failed, "
                  f"{report['validation_summary']['warnings']} warnings")
        
        if report.get('required_columns'):
            print("\n--- Model Requirements ---")
            print(f"Required columns: {len(report['required_columns'])}")
            if report['required_columns']:
                print(f"  ✅ {', '.join(report['required_columns'])}")
            
            missing_required = [col for col in report['required_columns'] 
                              if col not in report['columns']]
            if missing_required:
                print(f"  ❌ MISSING: {', '.join(missing_required)}")
        
        if report.get('optional_columns'):
            print(f"Optional columns: {len(report['optional_columns'])}")
            if report['optional_columns']:
                present = [col for col in report['optional_columns'] 
                          if col in report['columns']]
                missing = [col for col in report['optional_columns'] 
                          if col not in report['columns']]
                if present:
                    print(f"  ✅ Present: {', '.join(present)}")
                if missing:
                    print(f"  ⚠️  Missing: {', '.join(missing)}")
        
        if report.get('generated_columns'):
            print(f"Generated columns: {len(report['generated_columns'])}")
            if report['generated_columns']:
                print(f"  🔧 {', '.join(report['generated_columns'])}")
        
        print("\n--- Column Details ---")
        for col, details in report['columns'].items():
            status = details.get('status', '')
            if status:
                print(f"\n{col} {status}")
            else:
                print(f"\n{col}")
            
            print(f"  Type: {details['dtype']}")
            print(f"  Nulls: {details['null_count']:,} ({details['null_percentage']:.1f}%)")
            print(f"  Unique values: {details['unique_count']:,}")
            if details['sample_values']:
                print(f"  Sample: {details['sample_values']}")
            
            if 'validation_errors' in details:
                if details['validation_errors']:
                    for error in details['validation_errors']:
                        print(f"  ❌ {error}")
                elif details.get('passes_validation', False):
                    print(f"  ✅ Passes validation")
            
            if 'validation_warnings' in details and details['validation_warnings']:
                for warning in details['validation_warnings']:
                    print(f"  ⚠️  {warning}")
            
            if 'specification' in details:
                spec = details['specification']
                if 'description' in spec:
                    print(f"  Description: {spec['description']}")
        
        if report.get('numeric_summary'):
            print("\n--- Numeric Summary ---")
            for col, stats in report['numeric_summary'].items():
                if stats.get('null_count', 0) < report['total_rows']:
                    print(f"\n{col}:")
                    print(f"  Range: {stats['min']:.0f} - {stats['max']:.0f}")
                    print(f"  Mean: {stats['mean']:.1f} ± {stats['std']:.1f}")
                    if stats['null_count'] > 0:
                        print(f"  (N/A for {stats['null_count']} rows)")
                else:
                    print(f"\n{col}: All values are null")


def check_population_data(population_path: str, config_path: str = 'config/models.yaml'):
    """Standalone function to check population data against YAML specifications."""
    from core.loader import ModelLoader
    
    try:
        population = pd.read_csv(population_path)
        print(f"Loaded population from {population_path}")
        print(f"  Rows: {len(population):,}")
        print(f"  Columns: {list(population.columns)}")
    except FileNotFoundError:
        print(f"ERROR: Population file not found: {population_path}")
        return False
    
    loader = ModelLoader(config_path)
    loader.load_config()
    
    checker = DataChecker(config_path)
    is_valid, messages = checker.check_population(population, strict_mode=True, model_loader=loader)
    
    report = checker.generate_data_report(population, model_loader=loader)
    checker.print_report(report)
    
    if is_valid:
        print("\n✅ DATA VALIDATION PASSED - Ready to run simulation")
    else:
        print("\n❌ DATA VALIDATION FAILED - Please fix the issues above")
    
    return is_valid


if __name__ == "__main__":
    import sys
    population_path = sys.argv[1] if len(sys.argv) > 1 else 'data/test_population.csv'
    check_population_data(population_path)
EOF
echo -e "  ${GREEN}✓${NC} Created core/data_checker.py"

echo ""

# 4. Create model files
echo -e "${YELLOW}Creating model files...${NC}"

# models/age.py
cat > "${PROJECT_DIR}/models/age.py" << 'EOF'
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
EOF
echo -e "  ${GREEN}✓${NC} Created models/age.py"

# models/mortality.py
cat > "${PROJECT_DIR}/models/mortality.py" << 'EOF'
"""Age-specific mortality model."""

import pandas as pd
import numpy as np
from core.base_model import DemographicModel


class MortalityModel(DemographicModel):
    """Kills people based on age-specific mortality rates."""
    
    def __init__(self, config):
        super().__init__(config)
        self.required_columns = ['age', 'sex']
        self.generated_columns = ['alive']
        
        self.mortality_rates = config.get('data_registry', {}).get('mortality_rates')
        
        if self.mortality_rates is None:
            self.mortality_rates = {
                0: 5.0, 1: 0.5, 5: 0.2, 10: 0.2, 15: 0.5,
                20: 0.8, 25: 0.9, 30: 1.0, 35: 1.2, 40: 1.6,
                45: 2.0, 50: 3.0, 55: 4.5, 60: 7.0, 65: 12.0,
                70: 20.0, 75: 35.0, 80: 60.0, 85: 100.0,
            }
        
        self.rng = np.random.default_rng(seed=42)
    
    def _get_mortality_rate(self, age: int) -> float:
        """Get mortality rate for a given age (per 1000)."""
        if age < 1:
            return self.mortality_rates[0]
        elif age >= 85:
            return self.mortality_rates[85]
        else:
            for bracket in sorted(self.mortality_rates.keys()):
                if age < bracket:
                    return self.mortality_rates[bracket]
            return self.mortality_rates[85]
    
    def transition(self, population: pd.DataFrame, year: int) -> pd.DataFrame:
        if 'alive' not in population.columns:
            population['alive'] = True
        
        mortality_probs = population['age'].apply(
            lambda age: self._get_mortality_rate(age) / 1000.0
        )
        
        random_draws = self.rng.random(len(population))
        dies = random_draws < mortality_probs
        
        population.loc[dies, 'alive'] = False
        
        return population
    
    def get_parameters(self) -> dict:
        return {
            'type': 'age_specific_mortality',
            'rates': self.mortality_rates
        }
EOF
echo -e "  ${GREEN}✓${NC} Created models/mortality.py"

# models/education.py (stub for future)
cat > "${PROJECT_DIR}/models/education.py" << 'EOF'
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
EOF
echo -e "  ${GREEN}✓${NC} Created models/education.py (stub)"

echo ""

# 5. Create data files
echo -e "${YELLOW}Creating data files...${NC}"

# data/population_generator.py
cat > "${PROJECT_DIR}/data/population_generator.py" << 'EOF'
"""Generate synthetic test populations."""

import pandas as pd
import numpy as np
from typing import List, Dict


class PopulationGenerator:
    """Generates synthetic test populations for the simulation."""
    
    def __init__(self):
        self.rng = np.random.default_rng(seed=123)
    
    def generate_individuals(self, n_people: int, areas: List[str], 
                              age_distribution: Dict = None) -> pd.DataFrame:
        """Generate a synthetic population."""
        if age_distribution is None:
            age_distribution = {
                (0, 18): 0.20,
                (18, 30): 0.15,
                (30, 50): 0.30,
                (50, 65): 0.20,
                (65, 100): 0.15
            }
        
        ages = self._sample_ages(n_people, age_distribution)
        area_assignments = self.rng.choice(areas, size=n_people)
        sexes = self.rng.choice(['M', 'F'], size=n_people, p=[0.49, 0.51])
        
        df = pd.DataFrame({
            'person_id': range(1, n_people + 1),
            'age': ages,
            'sex': sexes,
            'area': area_assignments,
            'alive': True,
        })
        
        return df
    
    def _sample_ages(self, n: int, age_distribution: Dict) -> np.ndarray:
        """Sample ages from the given distribution."""
        ages = []
        
        for (min_age, max_age), proportion in age_distribution.items():
            n_in_group = int(n * proportion)
            group_ages = self.rng.integers(min_age, max_age + 1, size=n_in_group)
            ages.extend(group_ages)
        
        remaining = n - len(ages)
        if remaining > 0:
            first_min, first_max = list(age_distribution.keys())[0]
            extra_ages = self.rng.integers(first_min, first_max + 1, size=remaining)
            ages.extend(extra_ages)
        
        self.rng.shuffle(ages)
        return np.array(ages)


def create_test_population():
    """Quick function to generate a test population."""
    generator = PopulationGenerator()
    areas = [1, 2, 3]
    population = generator.generate_individuals(n_people=3000, areas=areas)
    
    print("Population generated:")
    print(f"Total: {len(population)} individuals")
    print(f"Areas: {population['area'].unique()}")
    print(f"\nAge distribution:")
    print(population['age'].describe())
    print(f"\nSex distribution:")
    print(population['sex'].value_counts())
    print(f"\nBy area:")
    print(population.groupby('area').size())
    
    return population


if __name__ == "__main__":
    pop = create_test_population()
    pop.to_csv('data/test_population.csv', index=False)
    print("\nTest population saved to 'data/test_population.csv'")
EOF
echo -e "  ${GREEN}✓${NC} Created data/population_generator.py"

echo ""

# 6. Create config file
echo -e "${YELLOW}Creating configuration file...${NC}"

cat > "${PROJECT_DIR}/config/models.yaml" << 'EOF'
# Data specifications - defines what the population data should look like
data_specs:
  required_columns:
    person_id:
      dtype: ["int64", "int32", "float64"]
      description: "Unique identifier for each individual"
      nullable: false
      unique: true
      range: [1, null]
      
    age:
      dtype: ["int64", "int32", "float64"]
      description: "Age in years"
      nullable: false
      range: [0, 120]
      
    sex:
      dtype: ["object", "string", "category"]
      description: "Sex of individual"
      nullable: false
      allowed_values: ["M", "F", "m", "f", "Male", "Female"]
      
    area:
      dtype: ["int64", "int32", "object", "string", "category"]
      description: "Geographic area identifier"
      nullable: false
      
    alive:
      dtype: ["bool", "object", "int64", "int32"]
      description: "Whether individual is alive"
      nullable: false
      allowed_values: [true, false, 1, 0, "True", "False", "true", "false"]
  
  optional_columns:
    birth_year:
      dtype: ["int64", "int32", "float64"]
      description: "Year of birth"
      nullable: true
      range: [1900, 2025]
      
    education_level:
      dtype: ["object", "string", "category", "int64"]
      description: "Highest education level attained"
      nullable: true
      allowed_values: ["none", "primary", "secondary", "tertiary", "postgraduate", 0, 1, 2, 3, 4]
      
    smoking_status:
      dtype: ["object", "string", "category", "bool"]
      description: "Smoking status"
      nullable: true
      allowed_values: ["never", "former", "current", "non-smoker", "smoker", true, false]
      
    bmi:
      dtype: ["float64", "int64"]
      description: "Body Mass Index"
      nullable: true
      range: [10, 60]
      
    income:
      dtype: ["float64", "int64"]
      description: "Annual income"
      nullable: true
      range: [0, 1000000]

# Model definitions
models:
  - name: "age"
    module_path: "models.age.AgeModel"
    enabled: true
    priority: 1
    requires_columns: 
      - age
    optional_columns: 
      - birth_year
    generates_columns: 
      - age
    config:
      increment: 1
      
  - name: "mortality"
    module_path: "models.mortality.MortalityModel"
    enabled: true
    priority: 2
    requires_columns: 
      - age
      - sex
    optional_columns: 
      - smoking_status
      - bmi
      - education_level
    generates_columns: 
      - alive
    config:
      mortality_table: "us_ssa_2020"
      
  - name: "education"
    module_path: "models.education.EducationModel"
    enabled: false
    priority: 3
    requires_columns:
      - age
      - education_level
    optional_columns:
      - parent_education
    generates_columns:
      - education_level
      - graduation_year
    config:
      enrollment_rates: "nces_2025"
EOF
echo -e "  ${GREEN}✓${NC} Created config/models.yaml"

echo ""

# 7. Create main run script
echo -e "${YELLOW}Creating main run script...${NC}"

cat > "${PROJECT_DIR}/run.py" << 'EOF'
#!/usr/bin/env python
"""
Simple microsimulation runner with data validation.
"""

import pandas as pd
from pathlib import Path
import logging
import sys

from core.engine import MicrosimulationEngine
from core.data_registry import DataRegistry
from core.loader import ModelLoader
from core.data_checker import check_population_data
from data.population_generator import create_test_population

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)


def main(skip_validation: bool = False):
    """Run the simulation with data validation."""
    
    Path('data').mkdir(exist_ok=True)
    Path('outputs').mkdir(exist_ok=True)
    
    # 1. Create or load population
    population_path = Path('data/test_population.csv')
    if population_path.exists():
        logger.info(f"Loading population from {population_path}")
        population = pd.read_csv(population_path)
    else:
        logger.info("Generating test population...")
        population = create_test_population()
        population.to_csv(population_path, index=False)
    
    logger.info(f"Population loaded: {len(population):,} individuals across {len(population['area'].unique())} areas")
    
    # 2. Validate data against model requirements (unless skipped)
    if not skip_validation:
        logger.info("\n" + "="*60)
        logger.info("RUNNING DATA VALIDATION")
        logger.info("="*60)
        
        is_valid = check_population_data(str(population_path))
        
        if not is_valid:
            logger.error("Data validation failed. Fix issues or run with --skip-validation")
            sys.exit(1)
        logger.info("Data validation passed!\n")
    
    # 3. Setup data registry
    data_registry = DataRegistry()
    data_registry.register('mortality_rates', {
        0: 4.0, 1: 0.4, 5: 0.2, 10: 0.2, 15: 0.5,
        20: 0.8, 25: 0.9, 30: 1.0, 35: 1.2, 40: 1.6,
        45: 2.0, 50: 3.0, 55: 4.5, 60: 7.0, 65: 12.0,
        70: 20.0, 75: 35.0, 80: 60.0, 85: 100.0
    })
    
    # 4. Load models
    loader = ModelLoader('config/models.yaml')
    models = loader.load_models(data_registry)
    logger.info(f"Loaded {len(models)} models")
    
    # 5. Create engine and run
    engine = MicrosimulationEngine(
        initial_population=population,
        models=models,
        data_registry=data_registry
    )
    
    # Run for 10 years
    final_population = engine.run(end_year=2035)
    
    # 6. Final summary
    logger.info("\n=== Simulation Complete ===")
    logger.info(f"Final population: {len(final_population):,}")
    
    if 'alive' in final_population.columns:
        alive = final_population[final_population['alive']].shape[0]
        dead = len(final_population) - alive
        logger.info(f"Alive: {alive:,}")
        logger.info(f"Died during simulation: {dead:,}")
        
        logger.info("\nBy area:")
        area_summary = final_population.groupby('area').apply(
            lambda x: f"Total: {len(x):,}, Alive: {x['alive'].sum():,}"
        )
        for area, summary in area_summary.items():
            logger.info(f"Area {area}: {summary}")
    
    # Save final population
    final_population.to_csv('outputs/final_population.csv', index=False)
    logger.info("Final population saved to 'outputs/final_population.csv'")


if __name__ == "__main__":
    import argparse
    
    parser = argparse.ArgumentParser(description='Run demographic microsimulation')
    parser.add_argument('--skip-validation', action='store_true',
                       help='Skip data validation (faster but less safe)')
    parser.add_argument('--check-only', action='store_true',
                       help='Only run data validation, not the simulation')
    parser.add_argument('--population', type=str, default='data/test_population.csv',
                       help='Path to population CSV file')
    
    args = parser.parse_args()
    
    if args.check_only:
        # Just run the data checker
        check_population_data(args.population)
    else:
        main(skip_validation=args.skip_validation)
EOF
echo -e "  ${GREEN}✓${NC} Created run.py"

# Make run.py executable
chmod +x "${PROJECT_DIR}/run.py"

echo ""

# 8. Create requirements.txt
echo -e "${YELLOW}Creating requirements.txt...${NC}"

cat > "${PROJECT_DIR}/requirements.txt" << 'EOF'
pandas>=1.3.0
numpy>=1.21.0
pyyaml>=6.0
EOF
echo -e "  ${GREEN}✓${NC} Created requirements.txt"

echo ""

# 9. Create README.md
echo -e "${YELLOW}Creating README.md...${NC}"

cat > "${PROJECT_DIR}/README.md" << 'EOF'
# Demographic Microsimulation

A modular, parallel demographic microsimulation framework with flexible data validation.

## Project Structure
