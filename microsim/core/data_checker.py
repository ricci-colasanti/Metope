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
