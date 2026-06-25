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
